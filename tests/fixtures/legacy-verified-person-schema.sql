-- Schema-only baseline for the disposable legacy PGlite tests.
-- Restored from the verified 2026-10-05 schema dump (SHA-256 a98b1125a1df1fb12573331cbd3a1f68c36a6851ed340264e9f32fc2966e1861).
-- Preserve the dump ACL despite the broader default grants in the test harness.

CREATE TABLE IF NOT EXISTS "public"."verified_person_accounts" (
    "person_reference_hash" "text" NOT NULL,
    "user_id" "uuid" NOT NULL,
    "verified_by" "uuid" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "clock_timestamp"() NOT NULL,
    "account_kind" "text",
    "is_primary" boolean DEFAULT false NOT NULL,
    "link_status" "text" DEFAULT 'verified'::"text" NOT NULL,
    "link_method" "text" DEFAULT 'identity_check'::"text" NOT NULL,
    CONSTRAINT "verified_person_accounts_account_kind_check" CHECK ((("account_kind" IS NULL) OR ("account_kind" = ANY (ARRAY['personal'::"text", 'company_rep'::"text", 'alias'::"text", 'professional'::"text", 'other'::"text"])))),
    CONSTRAINT "verified_person_accounts_link_method_check" CHECK (("link_method" = ANY (ARRAY['identity_check'::"text", 'manual'::"text", 'partner'::"text", 'internal'::"text"]))),
    CONSTRAINT "verified_person_accounts_link_status_check" CHECK (("link_status" = ANY (ARRAY['verified'::"text", 'review'::"text", 'revoked'::"text"]))),
    CONSTRAINT "verified_person_accounts_person_reference_hash_check" CHECK (("length"("person_reference_hash") = 64))
);

ALTER TABLE ONLY "public"."verified_person_accounts"
    ADD CONSTRAINT "verified_person_accounts_pkey" PRIMARY KEY ("person_reference_hash", "user_id");

ALTER TABLE ONLY "public"."verified_person_accounts"
    ADD CONSTRAINT "verified_person_accounts_user_unique" UNIQUE ("user_id");

CREATE UNIQUE INDEX "verified_person_accounts_one_primary_person_idx" ON "public"."verified_person_accounts" USING "btree" ("person_reference_hash") WHERE (("is_primary" = true) AND ("link_status" = 'verified'::"text"));

CREATE INDEX "verified_person_accounts_person_idx" ON "public"."verified_person_accounts" USING "btree" ("person_reference_hash");

CREATE INDEX "verified_person_accounts_verified_by_idx" ON "public"."verified_person_accounts" USING "btree" ("verified_by");

ALTER TABLE ONLY "public"."verified_person_accounts"
    ADD CONSTRAINT "verified_person_accounts_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."profiles"("id");

ALTER TABLE ONLY "public"."verified_person_accounts"
    ADD CONSTRAINT "verified_person_accounts_verified_by_fkey" FOREIGN KEY ("verified_by") REFERENCES "public"."profiles"("id");

ALTER TABLE "public"."verified_person_accounts" ENABLE ROW LEVEL SECURITY;

CREATE POLICY "verified_person_accounts_compliance_read" ON "public"."verified_person_accounts" FOR SELECT TO "authenticated" USING ("public"."platform_has_permission"('compliance.view'::"text"));

REVOKE ALL ON TABLE public.verified_person_accounts FROM PUBLIC, anon, authenticated;

GRANT ALL ON TABLE "public"."verified_person_accounts" TO "service_role";

CREATE OR REPLACE FUNCTION "public"."phase1_person_reference_digest"("p_reference" "text") RETURNS "bytea"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $_$
declare s text; r bytea; begin
 select n.nspname into s from pg_extension e join pg_namespace n on n.oid=e.extnamespace where e.extname='pgcrypto';
 execute format('select %I.digest($1, $2)',s) into r using p_reference,'sha256';
 return r;
end $_$;

REVOKE ALL ON FUNCTION "public"."phase1_person_reference_digest"("p_reference" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."phase1_person_reference_digest"("p_reference" "text") TO "service_role";
