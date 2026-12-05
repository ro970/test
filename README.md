# Copper Basin Q2 2026 PMPM reconciliation (synthetic data)

**Run:** `bash run.sh` (needs Python 3 and DuckDB, installed by the script). Rebuilds everything from `data/raw/*.csv`
and exits non-zero if an ERROR check fails or a member ID appears in `output/`.

**Outputs:** `output/pmpm_q2_2026.csv` (month x LOB, plus Q2 roll-up), `output/pmpm_by_provider_group_q2_2026.csv`,
`output/reconciliation_bridge.csv`, `output/dq_report.md` (checks + bridge to the control total).

## Lineage
raw CSVs -> `01_stage` (typed, IDs normalised via crosswalk) -> `02_claim_versions` -> `03_member_months`
-> `04_pmpm` -> `05_reconciliation` -> `06_dq_checks`. LOBs and parameters live in `seeds/` (add a row to
`seeds/lob.csv` for a new LOB such as C-SNP; no SQL change).

## Assumptions (confirmed with Lucas unless marked "decided")
- Target: $36,777.88, net, latest version per claim_id by received_date, void = zero, tolerance +/-0.5%.
- Service-month basis (Lucas "believes" Tomas does the same); later-received claims with Q2 service dates stay in Q2.
- Capitation excluded. No pharmacy lines found (check DQ16); treated as an assumption.
- Run-out: 90 days; flag is computed from the snapshot date (2026-12-03), so all three months are COMPLETE.
- Denominator (decided): eligibility spans; member counts for a month if enrolled on its last day; term_date inclusive;
  blank term_date = open-ended; one row per member-month. Any-day rule gives the same 94 member-months (DQ18).
- LOB (decided): eligibility LOB on service date drives numerator and denominator (no mismatches found).
- Member IDs normalised through the crosswalk (1 mapping).
- Provider group (decided): rendering_npi + dated roster; no match -> `UNMAPPED`, never dropped. Lucas gave no
  member-to-group attribution, so group figures are a **PMPM contribution** (group paid / LOB member-months), summing to the LOB PMPM.
- Small cells: group cells under 11 members are flagged; set `suppress_small_cells=1` in `seeds/params.csv` for real data.

## Open item for Lucas / Tomas
Control total only reconciles when each claim_id keeps just the rows at its latest received_date. Lines of multi-line
claims arrive on different dates, so this drops $38,200.54 of earlier-received lines that were never replaced or voided.
Line-level versioning would give $74,978.42. Please confirm which is intended.

## Findings
Q2 2026 PMPM is $391.25 overall: MEDICAID $460.53 and DSNP $337.66, reconciled exactly to finance's $36,777.88. Lab and
diagnostic services drive cost: the metabolic panel (80053) is the largest category at 24% of paid, and 32% within DSNP.
Monthly PMPM is volatile (DSNP $498 in April, $217 in May) because each line of business has only 12 to 19 members per month,
so one claim moves the number. The plan should present Q2 as a range with that caveat. The bigger risk: the shared rule
excludes $38.2k of lines (about half of non-void paid) that no void or replacement cancelled. Resolve that with finance
before the board meeting.
