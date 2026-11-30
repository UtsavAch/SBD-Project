#!/usr/bin/env python3
"""c10_stats.py - estatísticas do C10 a partir de results/results_olap.csv

Uso (na pasta do kit; funciona no Windows e dentro do container):
    python3 work/c10_stats.py reference
    python3 work/c10_stats.py reference fixed        # compara a 2.ª série com a 1.ª
    python3 work/c10_stats.py reference --last 5     # só as últimas 5 linhas desse label
    python3 work/c10_stats.py reference --out results/evidence/c10_stats_reference.txt

Para cada série mostra, no total e por query: n, média, desvio-padrão (n-1), mín, máx
e meia-largura do intervalo de confiança a 95 % (t de Student).
O total é calculado de três formas:
  soma 22 queries = soma dos 22 tempos de cada run (coluna `queries` do CSV)
  total_s do lab  = o `total` inteiro que o lab imprime e que o `lab summary` usa
  média geométrica = das 22 queries de cada run
Com duas séries compara-as e verifica o critério (redução >= 30 %).
Todos os números vêm só do CSV: guarde a saída em results/ para a citar no relatório.
"""
import csv
import json
import math
import statistics as st
import sys
from pathlib import Path

T95 = {1: 12.706, 2: 4.303, 3: 3.182, 4: 2.776, 5: 2.571, 6: 2.447, 7: 2.365, 8: 2.306, 9: 2.262}
CSV_PATH = Path(__file__).resolve().parent.parent / "results" / "results_olap.csv"
TARGET = 30.0
out = []


def say(s=""):
    out.append(s)


def desc(xs):
    n, m = len(xs), st.mean(xs)
    if n < 2:
        return dict(n=n, mean=m, s=float("nan"), min=m, max=m, ci=float("nan"))
    s = st.stdev(xs)
    return dict(n=n, mean=m, s=s, min=min(xs), max=max(xs),
                ci=T95.get(n - 1, 1.96) * s / math.sqrt(n))


def gmean(xs):
    return math.exp(sum(math.log(x) for x in xs) / len(xs))


class Series:
    def __init__(self, label, last=None):
        with open(CSV_PATH, newline="", encoding="utf-8") as f:
            rows = [r for r in csv.DictReader(f) if r["label"] == label]
        rows.sort(key=lambda r: r["timestamp"])
        if last:
            rows = rows[-last:]
        if not rows:
            sys.exit(f"Nenhuma linha com label '{label}' em {CSV_PATH}")
        self.label, self.rows = label, rows
        self.q = [{int(k): float(v) for k, v in json.loads(r["queries"]).items()} for r in rows]
        if any(set(d) != set(self.q[0]) for d in self.q):
            sys.exit(f"Série '{label}': nem todas as runs têm as mesmas queries.")
        self.qids = sorted(self.q[0])
        self.params = {(r["vu"], r["querysets"], r["dop"]) for r in rows}
        self.sum = [sum(d.values()) for d in self.q]
        self.total_s = [float(r["total_s"]) for r in rows]
        self.gm = [gmean(list(d.values())) for d in self.q]

    def per_query(self, qid):
        return desc([d[qid] for d in self.q])

    def totals(self):
        return [("soma 22 queries (s)", self.sum),
                ("total_s do lab (s)", self.total_s),
                ("média geométrica (s)", self.gm)]


def header(s):
    say(f"Série {s.label}: n = {len(s.rows)} runs, {s.rows[0]['timestamp']} .. {s.rows[-1]['timestamp']}"
        f"   (fonte: results/results_olap.csv)")
    p = ", ".join(f"vu={a} querysets={b} dop={c}" for a, b, c in sorted(s.params))
    say(f"Parâmetros: {p}")
    if len(s.params) > 1:
        say("AVISO: há parâmetros diferentes dentro desta série. Não compare estas runs.")
    if len(s.rows) != 5:
        say(f"AVISO: n = {len(s.rows)} (o enunciado pede 5 runs). Confirme que não mistura séries de bases diferentes.")


def report(s):
    say("=" * 96)
    header(s)
    say()
    say(f"{'total':24}{'n':>3}{'média':>10}{'s':>9}{'mín':>9}{'máx':>9}{'IC95 ±':>9}")
    means = {}
    for name, xs in s.totals():
        d = desc(xs)
        means[name] = d["mean"]
        say(f"{name:24}{d['n']:>3}{d['mean']:>10.3f}{d['s']:>9.3f}{d['min']:>9.3f}{d['max']:>9.3f}{d['ci']:>9.3f}")
    say()
    say(f"Alvo de {TARGET:.0f} % de redução: soma <= {means['soma 22 queries (s)'] * (1 - TARGET / 100):.2f} s;"
        f" total_s <= {means['total_s do lab (s)'] * (1 - TARGET / 100):.2f} s;"
        f" média geométrica <= {means['média geométrica (s)'] * (1 - TARGET / 100):.3f} s")
    say()
    pq = {q: s.per_query(q) for q in s.qids}
    tot = sum(d["mean"] for d in pq.values())
    say(f"{'query':6}{'média':>8}{'s':>8}{'mín':>8}{'máx':>8}{'IC95 ±':>8}{'% total':>9}{'% acum.':>9}")
    cum = 0.0
    for q in sorted(s.qids, key=lambda q: -pq[q]["mean"]):
        d = pq[q]
        cum += d["mean"]
        say(f"Q{q:<5}{d['mean']:>8.3f}{d['s']:>8.3f}{d['min']:>8.3f}{d['max']:>8.3f}{d['ci']:>8.3f}"
            f"{100 * d['mean'] / tot:>8.1f}%{100 * cum / tot:>8.1f}%")
    say()
    say("Ordem das runs (soma dos 22 tempos): "
        + "  ->  ".join(f"r{r['run']} {x:.2f}" for r, x in zip(s.rows, s.sum)))


def compare(a, b):
    say("=" * 96)
    say(f"COMPARAÇÃO: {b.label} contra {a.label}")
    if a.params != b.params:
        say("AVISO: parâmetros diferentes entre as séries. A comparação não é válida.")
    say()
    say(f"{'total':24}{a.label[:9]:>10}{b.label[:9]:>10}{'redução':>10}{'alvo 30%':>10}{'> s?':>7}")
    for (name, xa), (_, xb) in zip(a.totals(), b.totals()):
        da, db = desc(xa), desc(xb)
        red = 100 * (da["mean"] - db["mean"]) / da["mean"]
        spread = max(da["s"], db["s"])
        say(f"{name:24}{da['mean']:>10.3f}{db['mean']:>10.3f}{red:>9.1f}%{'sim' if red >= TARGET else 'não':>10}"
            f"{'sim' if abs(da['mean'] - db['mean']) > spread else 'não':>7}")
    say("(> s? = a diferença das médias é maior do que o desvio-padrão de cada série)")
    say()
    say(f"{'query':6}{a.label[:9]:>10}{b.label[:9]:>10}{'delta s':>9}{'b/a':>7}{'> s?':>7}")
    for q in sorted(a.qids, key=lambda q: -a.per_query(q)["mean"]):
        if q not in b.qids:
            continue
        da, db = a.per_query(q), b.per_query(q)
        delta = db["mean"] - da["mean"]
        say(f"Q{q:<5}{da['mean']:>10.3f}{db['mean']:>10.3f}{delta:>9.3f}{db['mean'] / da['mean']:>7.2f}"
            f"{'sim' if abs(delta) > max(da['s'], db['s']) else 'não':>7}")


def main():
    labels, last, outp = [], None, None
    args = sys.argv[1:]
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("--last", "--out"):
            if i + 1 >= len(args) or args[i + 1].startswith("--"):
                sys.exit(f"Falta o valor depois de {a}. Exemplo: "
                         "python work\\c10_stats.py reference --out results\\evidence\\c10_stats_reference.txt")
            if a == "--last":
                last = int(args[i + 1])
            else:
                outp = args[i + 1]
            i += 2
        else:
            labels.append(a)
            i += 1
    if not 1 <= len(labels) <= 2:
        sys.exit(__doc__)
    series = [Series(lb, last) for lb in labels]
    for s in series:
        report(s)
    if len(series) == 2:
        compare(*series)
    text = "\n".join(out)
    print(text)
    if outp:
        Path(outp).write_text(text + "\n", encoding="utf-8")
        print(f"\n(guardado em {outp})")


if __name__ == "__main__":
    main()
