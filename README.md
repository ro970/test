# Copper Basin Q2 2026 PMPM reconciliation (synthetic data)

**Run:** `bash run.sh` (needs Python 3 and DuckDB, installed by the script). Rebuilds everything from `data/raw/*.csv`
and exits non-zero if an ERROR check fails or a member ID appears in `output/`.

**Outputs:** `output/pmpm_q2_2026.csv` (month x LOB, plus Q2 roll-up), `output/pmpm_by_provider_group_q2_2026.csv`,
`output/reconciliation_bridge.csv`, `output/reconciliation_rerun.csv` (all three LOBs vs both control totals),
`output/pmpm_change_impact_csnp.csv` (before vs after C-SNP), `output/dq_report.md` (checks + bridges).

## Lineage
raw CSVs -> layout guard in `run.py` -> `01_stage` (typed, IDs normalised via crosswalk) -> `02_claim_versions` -> `03_member_months`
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

## C-SNP (added in stage 3)
- Files read by column name (`claims_csnp.csv` has a different column order); plan code `CSNP` maps to LOB `C-SNP` via `seeds/plan_map.csv`.
- Status rules live in `seeds/status_rules.csv`: A and R count as member-months (R is CMS-confirmed retro enrolment), T does not.
  One row per member-month: the duplicate June row is collapsed.
- Control totals live in `seeds/control_totals.csv`: DSNP+MEDICAID $36,777.88 (unchanged) and C-SNP $3,898.85 (all paid lines
  of latest versions, including lines outside eligibility: 1 line, $220, reported in DQ26). Same version rules; tolerance +/-0.5% assumed.
- Assumed no member sits in two LOBs in a month (checked in DQ27). C-SNP is not mapped to provider groups (out of scope).
- Guards that fail the run: column-name check on all six raw files (exit 2), unknown status or plan codes, unparseable
  months, claim_id collisions between claim files, either control total outside tolerance, any member ID in `output/`.

## Open item for Lucas / Tomas
Control total only reconciles when each claim_id keeps just the rows at its latest received_date. Lines of multi-line
claims arrive on different dates, so this drops $38,200.54 of earlier-received lines that were never replaced or voided.
Line-level versioning would give $74,978.42. Please confirm which is intended.

## Findings
Q2 2026 PMPM across all three lines is $373.18: MEDICAID $460.53, DSNP $337.66, C-SNP $259.92. Each line reconciles exactly to
finance (DSNP+MEDICAID $36,777.88; C-SNP $3,898.85). Adding C-SNP lowered the blended PMPM from $391.25 because its members cost
less per month, mostly in May and June. Lab and diagnostic services drive cost: the metabolic panel (80053) is the largest
DSNP/MEDICAID category. Cells are tiny (5 to 19 members per line per month), so one claim moves a month. The bigger risk: finance's
rule excludes $38.2k of DSNP/MEDICAID lines that no void or replacement cancelled. Resolve that before the board meeting.
