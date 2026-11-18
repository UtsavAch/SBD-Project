# Kit do laboratório SBD

Enunciados e instruções completas: ver o portal da cadeira.

```bash
docker compose up -d --wait        # da primeira vez faz o pull de ~4 GB de imagens
docker compose exec lab bash       # shell no container de trabalho
lab doctor                         # está tudo verde?
```

- `results/` — tudo o que o `lab` mede (CSV, logs, JSON, relatórios AWR). Faz parte da entrega.
- `work/` — os vossos scripts; dentro do container de trabalho estão em `/work/mine/`. A correção vai em `work/fix.sql`.
- Reset à base de dados: `docker compose down && docker compose up -d --wait`.
- Ligação a partir do vosso computador: `localhost:1521/FREEPDB1`, utilizadores `system/SbdLab2026`, `tpcc/tpcc`, `tpch/tpch`.
