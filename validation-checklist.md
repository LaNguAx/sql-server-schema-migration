# Production migration acceptance checklist

Keep this checklist and actual results in approved internal storage. Do not commit production metadata, data, scripts or screenshots to the public repository.

## Before migration

- [ ] Confirm source and target database names, instance and actual SQL Server engine version.
- [ ] Run preflight.sql in both databases; verify metadata visibility.
- [ ] Confirm selected schemas and intended owners. Resolve every existing object collision explicitly.
- [ ] Review cross-scope dependencies and prerequisites, including incoming references, dynamic SQL, synonyms and application jobs.
- [ ] Review table/column special features, encryption, RLS, triggers and identity/sequence behavior.
- [ ] Obtain authorized access and change approval. Agree on consistent source point, acceptable freshness, write pause or snapshot/backup strategy.
- [ ] Verify backups and recovery procedure, including how to avoid reversing unrelated target transactions.
- [ ] Generate reviewed CREATE-only SQL using SSMS 22; confirm object scope, context, dependencies, security and data-loading order.
- [ ] Rehearse against approved isolated copies; record runtime, blocking and log/storage usage.
- [ ] Agree on error handling, rollback boundaries, DBA signoff and cutover window.

## After migration — before cutover

- [ ] Verify expected schemas, owners and all intended object names/types against the consistent source.
- [ ] Compare column definitions, types, nullability, collations, defaults, computed expressions and generated values.
- [ ] Compare keys, foreign-key column mappings, CHECK constraints and their enabled/trusted states.
- [ ] Compare index definitions, column order, includes, filters, uniqueness, compression, partitioning and disabled states.
- [ ] Compare trigger definitions and enabled states; verify no unintended side effects.
- [ ] Compare views, procedures, functions, synonyms, sequences, types, XML collections and other required objects, including module settings and execution context.
- [ ] Verify approved grants/denies, ownership, users, roles, RLS policies, signing and effective rights using intended application identities.
- [ ] Compare exact COUNT_BIG(*) results under approved permissions and consistent source/target states. The preflight generates count statements but does not execute them. Exact counts may require scans and locks; schedule with the DBA.
- [ ] Compare actual data values using a reviewed method suitable for each table and type (e.g. keyed comparison or duplicate-aware comparison). Counts alone are insufficient; EXCEPT alone loses duplicate multiplicity. Checksums/hashes alone are not absolute proof. Account explicitly for expected generated-value differences.
- [ ] Verify identity counters and sequence state without consuming production sequence values or inserting test records.
- [ ] Validate integrity, including expected trusted constraints; do not blindly enable constraints or change intentional states.
- [ ] Validate any temporal/history, ledger, graph, memory-optimized, CDC, replication or other special requirements separately.
- [ ] Perform approved application smoke tests (including authz positive and negative authorization tests); avoid unapproved production mutations.
- [ ] Verify unrelated destination objects and data remain intact and source objects were not modified. Use baseline comparison and change/audit records as appropriate.
- [ ] Obtain DBA and application owner acceptance; retain internal evidence and approved recovery artifacts.

## Stop conditions

Unexpected object collision, missing dependency, ambiguous permission, unexpected data mismatch, unidentified feature, unexpected statement affecting outside-scope objects, failed batch, unacceptable locking/log growth, or inconsistent source state. Stop, preserve diagnostics internally, and follow the agreed recovery plan. Do not rerun a partially applied script blindly.

This checklist is a starting point, not a substitute for production change management or a database-specific review.
