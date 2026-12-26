from pathlib import Path
import re, unittest
root=Path(__file__).resolve().parents[1]
class Boundaries(unittest.TestCase):
    def setUp(self):
        self.sql=(root/'supabase/REFERENCE_ONLY/01_OWNER_CRM_REVIEW_REQUIRED.sql').read_text()
        self.preflight=(root/'supabase/00_READ_ONLY_PREFLIGHT.sql').read_text()
    def test_preflight_readonly(self):
        no_comments=re.sub(r'--[^\n]*','',self.preflight)
        self.assertTrue(no_comments.strip().startswith('select'))
        self.assertNotRegex(no_comments,r'(?i)\b(?:INSERT\s+INTO|UPDATE\s+public\.|DELETE\s+FROM|ALTER\s+TABLE|DROP\s+TABLE|CREATE\s+FUNCTION)\b')
    def test_review_gate(self):
        self.assertLess(self.sql.index("raise exception 'Review gate"),self.sql.index('create function'))
    def test_no_research_mutation(self):
        no_comments=re.sub(r'--[^\n]*','',self.sql)
        for forbidden in ['fx_research_runs','fx_ai_models','fx_engine_state','fx_paper_signals','fx_market_quotes','fx_worker_private','fx_owner_paper_snapshot']:
            self.assertNotIn(forbidden,no_comments)
    def test_owner_guard_and_permissions(self):
        self.assertIn("auth.jwt()->>'aal','') <> 'aal2'",self.sql)
        self.assertIn("role::text='owner' and status::text='active'",self.sql)
        for fn in ['list_members','change_membership','overview','save_lesson','save_announcement','set_maintenance','owner_session']:
            body=self.sql.split('create function public.fx_crm_'+fn+'_v1',1)[1].split('end $$;',1)[0]
            self.assertIn('perform public.fx_crm_require_owner_v1()',body)
        self.assertIn('from public,anon,authenticated',self.sql)
        self.assertIn('email_confirmed_at is not null',self.sql)
        self.assertIn("role::text='member' for update",self.sql)
    def test_duration_and_storage(self):
        for duration in ["'2_weeks'","'1_month'","'2_months'","'lifetime'"]:
            self.assertIn(duration,self.sql)
        self.assertIn("bucket_id='fxgoldlogic-education'",self.sql)
        self.assertNotIn("service_role", (root/'owner-crm/src/backend.ts').read_text())
if __name__=='__main__': unittest.main()
