#!/usr/bin/env python3
"""Adversarial validation: detect drift between two text corpora.

Labels corpus A (evaluation material) 0 and corpus B (real inputs) 1, fits a
multinomial Naive Bayes token-frequency classifier (add-1 smoothing), computes
deterministic 5-fold cross-validated AUC, and reports the top discriminating
tokens. AUC >= 0.60 means the corpora differ (drift). Feature log-odds name
the cause.

Usage: drift_check.py <corpusA> <corpusB> [--top N]
  corpusA/corpusB: a directory of .md/.txt files, or a single text file.
Exit: 0 = no drift detected, 2 = drift detected, 1 = usage or input error.

Caveats (both from the method's provenance, per ticket-eval):
- No detection is not proof of absence: a low AUC only means this model with
  these features could not separate the corpora.
- Compare like-for-like text (the same sections of the same document kinds):
  structurally different inputs make AUC an upper bound by construction.
"""
import math
import re
import sys
from collections import Counter
from pathlib import Path

DRIFT_THRESHOLD = 0.60
FOLDS = 5
TOP_DEFAULT = 10
TOKEN_RE = re.compile(r"[a-z0-9]{2,}")


def load_corpus(path_str):
    path = Path(path_str)
    if path.is_file():
        files = [path]
    elif path.is_dir():
        files = sorted(p for p in path.iterdir() if p.suffix in (".md", ".txt") and p.is_file())
    else:
        raise ValueError(f"not a file or directory: {path_str}")
    if len(files) < 2:
        raise ValueError(f"corpus needs at least 2 documents, found {len(files)} in {path_str}")
    docs = []
    for f in files:
        text = f.read_text(encoding="utf-8", errors="replace").lower()
        docs.append(Counter(TOKEN_RE.findall(text)))
    return docs


def train_nb(docs, labels):
    """Multinomial Naive Bayes with add-1 smoothing. Returns (counts0, counts1, n0, n1, vocab)."""
    counts = [Counter(), Counter()]
    for doc, label in zip(docs, labels):
        counts[label].update(doc)
    vocab = set(counts[0]) | set(counts[1])
    n0 = sum(counts[0].values())
    n1 = sum(counts[1].values())
    return counts[0], counts[1], n0, n1, vocab


def score_doc(doc, counts0, counts1, n0, n1, vocab):
    """Log-odds score for class 1 over class 0 (equal priors)."""
    v = len(vocab)
    score = 0.0
    for t, c in doc.items():
        if t in vocab:
            score += c * (math.log((counts1[t] + 1) / (n1 + v)) - math.log((counts0[t] + 1) / (n0 + v)))
    return score


def auc(pos_scores, neg_scores):
    """Mann-Whitney AUC; ties count 0.5."""
    wins = 0.0
    for p in pos_scores:
        for n in neg_scores:
            if p > n:
                wins += 1.0
            elif p == n:
                wins += 0.5
    return wins / (len(pos_scores) * len(neg_scores))


def main(argv):
    args = list(argv[1:])
    top_n = TOP_DEFAULT
    if "--top" in args:
        i = args.index("--top")
        try:
            top_n = int(args[i + 1])
        except (IndexError, ValueError):
            print("error: --top needs an integer", file=sys.stderr)
            return 1
        del args[i:i + 2]
    if len(args) != 2:
        print("Usage: drift_check.py <corpusA> <corpusB> [--top N]", file=sys.stderr)
        return 1
    try:
        docs_a = load_corpus(args[0])
        docs_b = load_corpus(args[1])
    except ValueError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1

    docs = docs_a + docs_b
    labels = [0] * len(docs_a) + [1] * len(docs_b)

    # Deterministic stratified interleave: fold = index % FOLDS within each corpus.
    folds = min(FOLDS, len(docs_a), len(docs_b))
    if folds < 2:
        print("error: need at least 2 documents per corpus", file=sys.stderr)
        return 1

    fold_aucs = []
    for k in range(folds):
        test_idx = [i for i in range(len(docs_a)) if i % folds == k] + \
                   [len(docs_a) + i for i in range(len(docs_b)) if i % folds == k]
        train_idx = [i for i in range(len(docs)) if i not in set(test_idx)]
        train_docs = [docs[i] for i in train_idx]
        train_labels = [labels[i] for i in train_idx]
        counts0, counts1, n0, n1, vocab = train_nb(train_docs, train_labels)
        if not vocab:
            continue
        pos, neg = [], []
        for i in test_idx:
            s = score_doc(docs[i], counts0, counts1, n0, n1, vocab)
            (pos if labels[i] == 1 else neg).append(s)
        if pos and neg:
            fold_aucs.append(auc(pos, neg))

    if not fold_aucs:
        print("error: no scorable fold", file=sys.stderr)
        return 1

    mean_auc = sum(fold_aucs) / len(fold_aucs)
    drift = mean_auc >= DRIFT_THRESHOLD

    # Full-data fit for feature diagnosis.
    counts0, counts1, n0, n1, vocab = train_nb(docs, labels)
    a_only = sorted((t for t in vocab if counts1[t] == 0 and counts0[t] > 0),
                    key=lambda t: -counts0[t])[:top_n]
    b_only = sorted((t for t in vocab if counts0[t] == 0 and counts1[t] > 0),
                    key=lambda t: -counts1[t])[:top_n]

    print(f"docs: A={len(docs_a)} B={len(docs_b)} vocab={len(vocab)}")
    print(f"auc: mean={mean_auc:.4f} folds={[round(a, 4) for a in fold_aucs]}")
    print(f"drift: {'YES (AUC >= %.2f)' % DRIFT_THRESHOLD if drift else 'none detected'}")
    print(f"top A-only tokens: {', '.join(f'{t}={counts0[t]}/{counts1[t]}' for t in a_only) or '-'}")
    print(f"top B-only tokens: {', '.join(f'{t}={counts0[t]}/{counts1[t]}' for t in b_only) or '-'}")
    return 2 if drift else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
