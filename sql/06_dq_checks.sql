-- 06_dq_checks: every check yields one row. severity ERROR + status FAIL stops the run.
create or replace table dq_results as
with checks as (
  select 'DQ01' id, 'ERROR' sev, 'Pipeline paid total within tolerance of finance control total' what,
         (select bool_and(within_tolerance) from recon_summary) ok,
         (select string_agg(scope_name || ': pipeline ' || pipeline_total || ' vs control ' || control_total || ' (' || diff_pct || '%)', '; ') from recon_summary) detail
  union all select 'DQ02','ERROR','Bridge ends exactly at pipeline total',
         (select bool_and(abs(b.end_total - r.pipeline_total) < 0.005)
            from (select scope_name, max_by(running_total, step) end_total from recon_bridge group by 1) b join recon_summary r using (scope_name)),
         (select string_agg(scope_name || ' bridge end ' || end_total, '; ') from (select scope_name, max_by(running_total, step) end_total from recon_bridge group by 1))
  union all select 'DQ03','ERROR','LOB table paid = provider-group table paid (no leakage)',
         (select abs(coalesce((select sum(paid_amt) from pmpm where period='Q2 2026' and lob<>'ALL'),0) -
                     (select sum(paid_amt) from claims_enriched)) < 0.005),
         'LOB paid ties to enriched claims'
  union all select 'DQ04','ERROR','Every final claim row maps to a configured LOB (seed table)',
         (select count(*) = 0 from claims_enriched where lob not in (select lob from lob_seed)),
         (select count(*) || ' rows with unconfigured/missing LOB (' || coalesce(sum(paid_amt),0) || ' USD)' from claims_enriched where lob not in (select lob from lob_seed))
  union all select 'DQ05','WARN','Claim LOB disagrees with eligibility LOB on service date',
         (select count(*) = 0 from claims_enriched where lob_claim <> lob and lob <> 'NO_ELIGIBILITY'),
         (select count(*) || ' rows' from claims_enriched where lob_claim <> lob and lob <> 'NO_ELIGIBILITY')
  union all select 'DQ06','WARN','Final claim rows with no eligibility on service date',
         (select count(*) = 0 from claims_enriched where lob = 'NO_ELIGIBILITY'),
         (select count(*) || ' rows' from claims_enriched where lob = 'NO_ELIGIBILITY')
  union all select 'DQ07','WARN','Final rows with missing or unmapped provider group (kept as UNMAPPED, not dropped)',
         (select count(*) = 0 from claims_enriched where group_id = 'UNMAPPED'),
         (select count(*) || ' rows, ' || coalesce(sum(paid_amt),0) || ' USD' from claims_enriched where group_id = 'UNMAPPED')
  union all select 'DQ08','WARN','line_no / service_date stable across versions of the same (claim_id, line_no)',
         (select count(*) = 0 from (select claim_id, line_no from stg_claims group by 1,2
                                    having count(distinct service_date) > 1 or count(distinct cpt) > 1 or count(distinct member_id) > 1)),
         (select count(*) || ' (claim_id, line_no) pairs change service_date/cpt/member across versions' from (select claim_id, line_no from stg_claims group by 1,2
                                    having count(distinct service_date) > 1 or count(distinct cpt) > 1 or count(distinct member_id) > 1))
  union all select 'DQ09','WARN','Void rows mirror the original line (same line, amount = -original)',
         (select count(*) = 0 from stg_claims v
            where v.freq_code = 8 and not exists (select 1 from stg_claims o where o.claim_id = v.claim_id and o.line_no = v.line_no
                                                   and o.freq_code = 1 and o.paid_amt = -v.paid_amt)),
         (select count(*) || ' void rows without an exact mirror' from stg_claims v
            where v.freq_code = 8 and not exists (select 1 from stg_claims o where o.claim_id = v.claim_id and o.line_no = v.line_no
                                                   and o.freq_code = 1 and o.paid_amt = -v.paid_amt))
  union all select 'DQ10','WARN','Claims with several rows tied on the latest received_date',
         (select count(*) = 0 from claim_status where rows_at_latest > 1),
         (select count(*) || ' claims (all rows at the latest date are kept; see README)' from claim_status where rows_at_latest > 1)
  union all select 'DQ11','WARN','Multi-line claims where finance rule drops earlier-received lines with no replacement',
         (select count(*) = 0 from claim_row_class c, params p where row_class = 'EARLIER_RECEIVED_LINE_NOT_REPLACED' and c.service_date between p.period_start and p.period_end),
         (select count(*) || ' Q2 rows, ' || coalesce(sum(paid_amt),0) || ' USD excluded (DSNP+MEDICAID); line-level alternative total would be ' || (select line_level_alt_total from recon_summary where source = 'CORE')
            from claim_row_class c, params p where row_class = 'EARLIER_RECEIVED_LINE_NOT_REPLACED' and c.source = 'CORE' and c.service_date between p.period_start and p.period_end)
  union all select 'DQ12','WARN','Raw rows with service date outside the reporting period',
         (select count(*) = 0 from stg_claims, params p where service_date not between p.period_start and p.period_end),
         (select count(*) || ' raw rows' from stg_claims, params p where service_date not between p.period_start and p.period_end)
  union all select 'DQ13','WARN','Duplicate or overlapping eligibility segments (same member, overlapping dates)',
         (select count(*) = 0 from stg_elig a join stg_elig b on a.member_id = b.member_id and a.eff_date <= coalesce(b.term_date, date '9999-12-31')
                and b.eff_date <= coalesce(a.term_date, date '9999-12-31') and (a.eff_date, a.lob, a.term_date) <> (b.eff_date, b.lob, b.term_date)
                and a.eff_date < b.eff_date),
         (select count(*) || ' overlapping pairs' from stg_elig a join stg_elig b on a.member_id = b.member_id and a.eff_date <= coalesce(b.term_date, date '9999-12-31')
                and b.eff_date <= coalesce(a.term_date, date '9999-12-31') and (a.eff_date, a.lob, a.term_date) <> (b.eff_date, b.lob, b.term_date)
                and a.eff_date < b.eff_date)
  union all select 'DQ14','WARN','Member-months where a member holds two LOBs in the same month',
         (select count(*) = 0 from member_months where n_lob > 1), (select count(*) || ' member-months' from member_months where n_lob > 1)
  union all select 'DQ15','INFO','Crosswalk: chained or one-to-many mappings',
         ((select count(*) from (select old_member_id from xwalk group by 1 having count(*) > 1)) = 0
            and not exists (select 1 from xwalk a join xwalk b on a.new_member_id = b.old_member_id)),
         (select count(*) || ' mappings; applied to ' || (select count(*) from stg_claims where member_id <> member_id_raw) || ' claim rows and '
            || (select count(*) from stg_elig where member_id <> member_id_raw) || ' eligibility rows' from xwalk)
  union all select 'DQ16','WARN','Pharmacy-type lines in the claim extract (J-codes / NDC-like / non 5-char CPT)',
         (select count(*) = 0 from stg_claims where source = 'CORE' and (cpt like 'J%' or length(cpt) <> 5)),
         (select count(*) || ' lines' from stg_claims where source = 'CORE' and (cpt like 'J%' or length(cpt) <> 5))
  union all select 'DQ17','INFO','Months inside the run-out window (flagged INCOMPLETE)',
         (select count(*) = 0 from pmpm_monthly where is_incomplete),
         (select count(*) || ' LOB-months incomplete at snapshot ' || (select snapshot_date from params) from pmpm_monthly where is_incomplete)
  union all select 'DQ18','INFO','Member-month convention sensitivity: end-of-month vs any-day',
         (select (select count(*) from member_months where src = 'SPAN') = (select count(*) from member_months_anyday)),
         (select 'end-of-month ' || (select count(*) from member_months where src = 'SPAN') || ' vs any-day ' || (select count(*) from member_months_anyday) || ' member-months (DSNP, MEDICAID)')
  union all select 'DQ19','WARN','Final rows with non-positive paid amount',
         (select count(*) = 0 from claims_final where paid_amt <= 0), (select count(*) || ' rows' from claims_final where paid_amt <= 0)
  union all select 'DQ20','INFO','Provider-group cells below minimum cell size',
         (select count(*) = 0 from pmpm_by_group where small_cell), (select count(*) filter (where small_cell) || ' of ' || count(*) || ' group cells below min size (suppress_small_cells=' || (select suppress_small_cells from params) || ')' from pmpm_by_group)
  union all select 'DQ21','ERROR','C-SNP status codes are all defined in seeds/status_rules.csv (new vendor codes fail loudly)',
         (select count(*) = 0 from stg_elig_csnp where status not in (select status from status_rules)),
         (select count(*) || ' rows with unknown status: ' || coalesce(string_agg(distinct status, ','), '-') from stg_elig_csnp where status not in (select status from status_rules))
  union all select 'DQ22','ERROR','C-SNP plan codes all map to a configured LOB (seeds/plan_map.csv)',
         (select count(*) = 0 from stg_elig_csnp where plan_code not in (select plan_code from plan_map)),
         (select count(*) || ' rows with unmapped plan: ' || coalesce(string_agg(distinct plan_code, ','), '-') from stg_elig_csnp where plan_code not in (select plan_code from plan_map))
  union all select 'DQ23','ERROR','C-SNP cov_month parses as YYYY-MM',
         (select count(*) = 0 from stg_elig_csnp where month_start is null), (select count(*) || ' unparseable cov_month rows' from stg_elig_csnp where month_start is null)
  union all select 'DQ24','ERROR','claim_id never appears in both claim files',
         (select count(*) = 0 from (select claim_id from stg_claims group by 1 having count(distinct source) > 1)),
         (select count(*) || ' colliding claim_ids' from (select claim_id from stg_claims group by 1 having count(distinct source) > 1))
  union all select 'DQ25','WARN','C-SNP duplicate member-month rows in eligibility (collapsed to one)',
         (select count(*) = 0 from (select member_id, month_start from stg_elig_csnp group by 1,2 having count(*) > 1)),
         (select count(*) || ' duplicated member-months removed' from (select member_id, month_start from stg_elig_csnp group by 1,2 having count(*) > 1))
  union all select 'DQ26','WARN','C-SNP paid lines whose member has no countable C-SNP member-month in the service month (kept, per finance)',
         (select count(*) = 0 from claims_enriched e where e.source = 'CSNP' and not exists
            (select 1 from member_months m where m.member_id = e.member_id and m.month_start = e.month_start and m.lob = 'C-SNP')),
         (select count(*) || ' lines, ' || coalesce(sum(e.paid_amt),0) || ' USD' from claims_enriched e where e.source = 'CSNP' and not exists
            (select 1 from member_months m where m.member_id = e.member_id and m.month_start = e.month_start and m.lob = 'C-SNP'))
  union all select 'DQ27','WARN','Member holds more than one LOB in the same month (cross-LOB overlap; assumed none)',
         (select count(*) = 0 from (select member_id, month_start from member_months group by 1,2 having count(distinct lob) > 1)),
         (select count(*) || ' member-months' from (select member_id, month_start from member_months group by 1,2 having count(distinct lob) > 1))
  union all select 'DQ28','INFO','C-SNP member-months: retro-added (R) counted, terminated (T) not counted',
         (select count(*) = 0 from stg_elig_csnp where status = 'R'),
         (select 'R counted: ' || count(*) filter (where status = 'R') || ' rows; T excluded: ' || count(*) filter (where status = 'T') || ' rows' from stg_elig_csnp)
)
select id as check_id, sev as severity, what as description,
       case when ok then 'PASS' else case when sev = 'ERROR' then 'FAIL' when sev = 'WARN' then 'FLAG' else 'NOTE' end end as status,
       detail
from checks order by id;
