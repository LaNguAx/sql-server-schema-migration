# SQL Server schema migration — SSMS 22

## Goal

Copy complete SQL Server schemas (example scope: `PORTAL` and `authz`) between two databases on the same SQL Server instance. Preserve tables and rows, constraints, indexes, views, procedures, functions, triggers, synonyms, sequences, user-defined types, ownership, relevant permissions and required dependencies. Keep the source unchanged and unrelated target objects untouched.

**Production safety:** this is a runbook, not an approved or tested deployment. SSMS 22 is the client version; verify the actual SQL Server engine version. There is no universal recursive COPY SCHEMA command. Generate Scripts supports a subset of database object types. Never publish real production-generated SQL, data, inventory results, credentials or database/server names to this public repository.

## 1. Read-only preflight

Open [preflight.sql](preflight.sql) in SSMS. Select the source database, run the file and verify the first result set. Repeat in the target database. Keep all output in approved internal storage.

- Confirm both schemas exist in the source and your account has sufficient metadata visibility.
- If destination objects conflict, STOP. Do not overwrite, merge or silently skip them. Existing empty schemas require ownership and permissions review.
- Review objects, row estimates, types, cross-schema foreign keys, recorded dependencies, synonyms, principals, indexes and special table/column features.
- Catalogs cannot discover every dependency (dynamic SQL, jobs, external applications, encrypted modules). Review separately.
- Confirm engine version/edition, collation, compatibility, filegroups, partition schemes, full-text catalogs, encryption prerequisites, log capacity, storage, security and change approval with the DBA.

## 2. Consistency, rehearsal and recovery

Coordinate with the DBA. Establish verified recoverability of both databases and a rollback plan that will not undo unrelated destination transactions. A copy-only full backup is an option; it does not alter the differential base. Rehearse on approved isolated restored copies.

Prefer an approved consistent source, e.g. a restored backup, supported database snapshot, or coordinated pause of relevant writes and DDL. Snapshots consume storage and add I/O. Backup/snapshot data may be stale by cutover; agree on acceptable freshness. Do not use NOLOCK. Prevent conflicting destination writes. Measure duration, locking and transaction-log growth in rehearsal.

## 3. SSMS 22 Generate Scripts — preferred first option

1. Object Explorer: right-click the approved source database > **Tasks > Generate Scripts**.
2. Choose **Select specific database objects**. Select schema objects if they need creating, and explicitly select all supported objects contained in the two schemas according to the inventory. Selecting a schema alone does not guarantee selection of every contained object. If reusing empty schemas, omit their CREATE SCHEMA statements after reviewing ownership.
3. **Set Scripting Options > Save to file** in approved secure storage > **Advanced**.
4. Use these baseline settings. Actual options depend on engine/version, selected objects and features.

| Advanced option | Recommended value |
|---|---|
| Types of data to script | Schema and data for small, ordinary, rehearsed datasets; Schema only for large/special cases |
| Script DROP and CREATE | Script CREATE |
| Script USE DATABASE | False; explicitly verify target before execution |
| Check for object existence | False; do not silently skip collisions |
| Continue scripting on error | False (generation only, not execution) |
| Generate script for dependent objects | False initially; explicitly identify and approve missing prerequisites |
| Schema qualify object names | True |
| Convert UDDTs to base types | False |
| Script indexes | True |
| Script triggers | True |
| Script primary keys / foreign keys / unique keys / check constraints / defaults | True |
| Script extended properties / collation | True |
| Include system constraint names | True |
| Script object-level permissions | True, subject to security review; separately check schema and column grants/denies |
| Script data compression options | True when relevant |
| Script full-text indexes | True when relevant; check catalogs separately |
| Script logins | False |
| Script for server version / engine type | Match actual target engine |
| Change tracking, bindings, statistics and other feature options | Review individually |

5. Generate and save the script. **Do not run it yet.** Compare scripted objects against the preflight.
6. Review the entire SQL: database context, source references inside modules and synonyms, filegroups, prerequisites, outside-scope objects, destructive commands, security changes, and trigger side effects. Some ALTER statements are legitimate constraint creation; verify scope. Do not globally replace database names without understanding each reference.
7. Rehearse in an isolated destination. Verify object creation and data loading order, cyclic foreign keys, triggers, identity counters and special features.
8. Only after DBA approval execute reviewed SQL against a verified target. Use explicit context guards, approved transaction boundaries and error handling. SSMS SQLCMD mode supports `:ON ERROR EXIT` but stopping does not roll back prior batches. Generated SQL is not inherently atomic. A single huge transaction can cause blocking and log growth.

## 4. Large datasets or many objects

For large datasets, generate **Schema only** first and use an approved server-side explicit-column INSERT INTO target SELECT from source or SMO transfer/bulk-copy tooling. Since both databases are on the same instance, no CSV export or workstation data round trip is necessary.

Plan prerequisites, tables, data loading, keys, indexes, constraints, triggers, modules and security in a tested order. Do not blindly loop over tables with SELECT *. Identity columns, computed columns, generated values, rowversion and special table types require specific handling.

For many objects or repeated migrations, use SQL Server Management Objects (SMO) through an approved PowerShell SqlServer module to enumerate schema-owned objects and generate scripts. Its Transfer class can transfer selected objects and bulk-copy data. Use explicit object lists, script generation before transfer, and review dependency expansion. No automatic deployment is included because actual metadata and consistency requirements have not been inspected.

## 5. Feature-specific review

| Feature | Handling |
|---|---|
| Identity | Preserve explicit IDs when required; verify counter state, not just MAX(id) |
| Computed, generated, rowversion columns | Handle separately; rowversion normally regenerates on insert |
| Foreign keys / CHECK constraints | Plan order and cycles; preserve intended enabled/trusted status |
| Triggers | Avoid unintended side effects during loading; preserve intended state |
| Sequences | Verify next-value behavior, caching, cycling and exhaustion |
| Temporal, ledger, graph, memory-optimized tables | Dedicated migration plan including historical/generated data |
| CDC, replication, change tracking | Operational state/history is not equivalent to definitions |
| UDT/CLR/XML types, partitions, full-text | Verify approved prerequisites |
| Security/RLS | Review owners, users, roles, schema/object/column grants and denies, execution context, module signatures and policies; ensure no rows silently filtered |
| Encryption | Confirm authorized access to definitions, keys and certificates |
| Dynamic SQL, external references and synonyms | Review separately; dependency metadata is incomplete |

## 6. Validation

Use [validation-checklist.md](validation-checklist.md). Compare the target against the consistent source. Exact row counts alone do not prove identical data.

## Microsoft documentation

- [Generate and Publish Scripts wizard](https://learn.microsoft.com/en-us/ssms/scripting/generate-and-publish-scripts-wizard)
- [SMO: Transferring data](https://learn.microsoft.com/en-us/sql/relational-databases/server-management-objects-smo/tasks/transferring-data)
- [Database snapshots](https://learn.microsoft.com/en-us/sql/relational-databases/databases/database-snapshots-sql-server)
- [Copy-only backups](https://learn.microsoft.com/en-us/sql/relational-databases/backup-restore/copy-only-backups-sql-server)
- [SQL expression dependencies](https://learn.microsoft.com/en-us/sql/relational-databases/system-catalog-views/sys-sql-expression-dependencies-transact-sql)
- [Metadata visibility](https://learn.microsoft.com/en-us/sql/relational-databases/security/metadata-visibility-configuration)
- [SQLCMD commands](https://learn.microsoft.com/en-us/sql/tools/sqlcmd/sqlcmd-commands)

**Next action:** run the read-only preflight in both databases and review results internally. No production DDL/DML until the exact plan has been rehearsed and approved.
