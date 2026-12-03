/*
Read-only preflight for selected SQL Server schemas.
Run separately in SOURCE and TARGET databases in SSMS 22.
SQL Server 2012+ baseline; check actual engine capabilities.
No DDL, DML, table scans or changes to database settings.
Results contain internal metadata: do not upload publicly.
Metadata may be incomplete without appropriate permissions.
*/
SET NOCOUNT ON;

-- Scope: change these two literals if reusing this script.
DECLARE @Schema1 sysname = N'PORTAL';
DECLARE @Schema2 sysname = N'authz';

-- 1. Verify database context and visibility.
SELECT @@SERVERNAME AS ServerName, DB_NAME() AS DatabaseName,
       SERVERPROPERTY('ProductVersion') AS EngineVersion,
       SERVERPROPERTY('Edition') AS Edition,
       HAS_PERMS_BY_NAME(DB_NAME(), 'DATABASE', 'VIEW DEFINITION') AS CanViewDatabaseDefinitions;
SELECT name, compatibility_level, collation_name, recovery_model_desc,
       snapshot_isolation_state_desc, is_read_committed_snapshot_on,
       is_read_only
FROM sys.databases WHERE database_id = DB_ID();

-- 2. Expected schemas and owners (NULL means missing or not visible).
SELECT requested.SchemaName, s.schema_id, USER_NAME(s.principal_id) AS SchemaOwner
FROM (VALUES (@Schema1), (@Schema2)) AS requested(SchemaName)
LEFT JOIN sys.schemas AS s ON s.name = requested.SchemaName;

-- 3. All visible user-defined schema-scoped objects, including constraints.
SELECT s.name AS SchemaName, o.name AS ObjectName, o.type_desc,
       OBJECT_NAME(o.parent_object_id) AS ParentObject,
       USER_NAME(o.principal_id) AS ExplicitObjectOwner
FROM sys.objects AS o
JOIN sys.schemas AS s ON s.schema_id = o.schema_id
WHERE s.name IN (@Schema1, @Schema2) AND o.is_ms_shipped = 0
ORDER BY s.name, o.type_desc, o.name;

SELECT s.name AS SchemaName, o.type_desc, COUNT_BIG(*) AS ObjectCount
FROM sys.objects AS o
JOIN sys.schemas AS s ON s.schema_id = o.schema_id
WHERE s.name IN (@Schema1, @Schema2) AND o.is_ms_shipped = 0
GROUP BY s.name, o.type_desc
ORDER BY s.name, o.type_desc;

-- 4. Approximate table row counts from metadata, not exact counts.
SELECT s.name AS SchemaName, t.name AS TableName,
       SUM(CONVERT(bigint,p.rows)) AS ApproximateRows
FROM sys.tables AS t
JOIN sys.schemas AS s ON s.schema_id = t.schema_id
LEFT JOIN sys.partitions AS p ON p.object_id = t.object_id AND p.index_id IN (0,1)
WHERE s.name IN (@Schema1,@Schema2)
GROUP BY s.name, t.name
ORDER BY ApproximateRows DESC, s.name, t.name;

-- 5. Table and column metadata. Available feature flags vary by engine.
-- Inspect temporal/history, ledger, graph, memory-optimized, CDC,
-- replication, generated/hidden columns, encryption, and similar flags.
SELECT s.name AS SchemaName, t.*
FROM sys.tables AS t JOIN sys.schemas AS s ON s.schema_id = t.schema_id
WHERE s.name IN (@Schema1,@Schema2)
ORDER BY s.name,t.name;

SELECT s.name AS SchemaName, t.name AS TableName,
       TYPE_SCHEMA_NAME = SCHEMA_NAME(ty.schema_id), ty.name AS TypeName, c.*
FROM sys.columns AS c
JOIN sys.tables AS t ON t.object_id = c.object_id
JOIN sys.schemas AS s ON s.schema_id = t.schema_id
JOIN sys.types AS ty ON ty.user_type_id = c.user_type_id
WHERE s.name IN (@Schema1,@Schema2)
ORDER BY s.name,t.name,c.column_id;

-- 6. Foreign keys in either direction, including outside-scope references.
SELECT ps.name AS FromSchema, pt.name AS FromTable, fk.name AS ForeignKeyName,
       rs.name AS ToSchema, rt.name AS ToTable,
       fk.is_disabled, fk.is_not_trusted,
       fk.delete_referential_action_desc, fk.update_referential_action_desc,
       CASE WHEN ps.name IN (@Schema1,@Schema2)
                 AND rs.name IN (@Schema1,@Schema2)
            THEN 'Within scope' ELSE 'Cross-scope: review' END AS Scope
FROM sys.foreign_keys AS fk
JOIN sys.tables AS pt ON pt.object_id = fk.parent_object_id
JOIN sys.schemas AS ps ON ps.schema_id = pt.schema_id
JOIN sys.tables AS rt ON rt.object_id = fk.referenced_object_id
JOIN sys.schemas AS rs ON rs.schema_id = rt.schema_id
WHERE ps.name IN (@Schema1,@Schema2) OR rs.name IN (@Schema1,@Schema2)
ORDER BY ps.name,pt.name,fk.name;

-- 7. Recorded SQL dependencies. Dynamic SQL and unresolved references
-- are NOT fully captured. Incoming references from other DBs are not
-- discovered by querying this database alone.
SELECT OBJECT_SCHEMA_NAME(d.referencing_id) AS FromSchema,
       OBJECT_NAME(d.referencing_id) AS FromObject,
       d.referencing_class_desc,
       d.referenced_server_name, d.referenced_database_name,
       COALESCE(d.referenced_schema_name,
                CASE WHEN d.referenced_class = 1 THEN OBJECT_SCHEMA_NAME(d.referenced_id) END) AS ToSchema,
       d.referenced_entity_name, d.referenced_class_desc,
       d.referenced_id, d.is_caller_dependent, d.is_ambiguous
FROM sys.sql_expression_dependencies AS d
WHERE (d.referencing_class = 1 AND OBJECT_SCHEMA_NAME(d.referencing_id) IN (@Schema1,@Schema2))
   OR (d.referenced_class = 1 AND OBJECT_SCHEMA_NAME(d.referenced_id) IN (@Schema1,@Schema2))
   OR (d.referenced_server_name IS NULL
       AND (d.referenced_database_name IS NULL OR d.referenced_database_name = DB_NAME())
       AND d.referenced_schema_name IN (@Schema1,@Schema2))
ORDER BY FromSchema,FromObject,ToSchema,d.referenced_entity_name;

-- 8. Synonyms (including synonyms outside scope that may reference it).
-- Inspect base_object_name locally; SQL Server does not guarantee
-- that this name is resolvable.
SELECT s.name AS SchemaName, sy.name AS SynonymName, sy.base_object_name
FROM sys.synonyms AS sy
JOIN sys.schemas AS s ON s.schema_id = sy.schema_id
ORDER BY s.name,sy.name;

-- 9. User-defined types and XML schema collections.
SELECT s.name AS SchemaName, ty.name AS TypeName, ty.is_table_type,
       ty.is_assembly_type, ty.max_length, ty.precision, ty.scale
FROM sys.types AS ty JOIN sys.schemas AS s ON s.schema_id = ty.schema_id
WHERE s.name IN (@Schema1,@Schema2) AND ty.is_user_defined = 1
ORDER BY s.name,ty.name;

SELECT s.name AS SchemaName, x.name AS CollectionName
FROM sys.xml_schema_collections AS x
JOIN sys.schemas AS s ON s.schema_id = x.schema_id
WHERE s.name IN (@Schema1,@Schema2)
ORDER BY s.name,x.name;

-- 10. Identity and sequence metadata. Capture against consistent source.
SELECT s.name AS SchemaName,t.name AS TableName,c.name AS IdentityColumn,
       c.seed_value,c.increment_value,c.last_value,c.is_not_for_replication
FROM sys.identity_columns AS c
JOIN sys.tables AS t ON t.object_id = c.object_id
JOIN sys.schemas AS s ON s.schema_id = t.schema_id
WHERE s.name IN (@Schema1,@Schema2)
ORDER BY s.name,t.name;

SELECT s.name AS SchemaName,q.*
FROM sys.sequences AS q JOIN sys.schemas AS s ON s.schema_id = q.schema_id
WHERE s.name IN (@Schema1,@Schema2)
ORDER BY s.name,q.name;

-- 11. Indexes (including indexes on views), columns and storage.
SELECT s.name AS SchemaName,o.name AS ObjectName,i.name AS IndexName,
       i.type_desc,i.is_unique,i.is_primary_key,i.is_unique_constraint,
       i.is_disabled,i.has_filter,i.filter_definition,ds.name AS DataSpaceName,
       ic.key_ordinal,ic.is_descending_key,ic.is_included_column,c.name AS ColumnName
FROM sys.indexes AS i
JOIN sys.objects AS o ON o.object_id = i.object_id
JOIN sys.schemas AS s ON s.schema_id = o.schema_id
LEFT JOIN sys.data_spaces AS ds ON ds.data_space_id = i.data_space_id
LEFT JOIN sys.index_columns AS ic ON ic.object_id = i.object_id AND ic.index_id = i.index_id
LEFT JOIN sys.columns AS c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
WHERE s.name IN (@Schema1,@Schema2) AND i.index_id > 0
ORDER BY s.name,o.name,i.index_id,ic.index_column_id;

-- 12. Check constraints and DML triggers.
SELECT s.name AS SchemaName,t.name AS TableName,cc.name AS ConstraintName,
       cc.is_disabled,cc.is_not_trusted,cc.is_not_for_replication
FROM sys.check_constraints AS cc
JOIN sys.tables AS t ON t.object_id = cc.parent_object_id
JOIN sys.schemas AS s ON s.schema_id = t.schema_id
WHERE s.name IN (@Schema1,@Schema2)
ORDER BY s.name,t.name,cc.name;

SELECT s.name AS SchemaName,o.name AS ParentObject,tr.name AS TriggerName,
       tr.is_disabled,tr.is_instead_of_trigger,tr.is_not_for_replication
FROM sys.triggers AS tr
JOIN sys.objects AS o ON o.object_id = tr.parent_id
JOIN sys.schemas AS s ON s.schema_id = o.schema_id
WHERE tr.parent_class = 1 AND s.name IN (@Schema1,@Schema2)
ORDER BY s.name,o.name,tr.name;

-- 13. Module definition visibility and execution context.
-- NULL definition can indicate encryption or missing metadata permissions.
SELECT s.name AS SchemaName,o.name AS ObjectName,o.type_desc,
       CASE WHEN m.definition IS NULL THEN 0 ELSE 1 END AS DefinitionVisible,
       m.is_schema_bound,m.uses_ansi_nulls,m.uses_quoted_identifier,
       m.execute_as_principal_id
FROM sys.sql_modules AS m
JOIN sys.objects AS o ON o.object_id = m.object_id
JOIN sys.schemas AS s ON s.schema_id = o.schema_id
WHERE s.name IN (@Schema1,@Schema2)
ORDER BY s.name,o.name;

-- 14. Direct permissions on selected schemas, objects/columns, types
-- and XML collections. These are NOT effective permissions.
SELECT p.class_desc,p.state_desc,p.permission_name,
       USER_NAME(p.grantee_principal_id) AS Grantee,
       USER_NAME(p.grantor_principal_id) AS Grantor,
       COALESCE(ss.name,os.name,ts.name,xs.name) AS SchemaName,
       COALESCE(o.name,ty.name,x.name) AS EntityName,
       CASE WHEN p.class = 1 AND p.minor_id > 0
            THEN COL_NAME(p.major_id,p.minor_id) END AS ColumnName
FROM sys.database_permissions AS p
LEFT JOIN sys.schemas AS ss ON p.class = 3 AND ss.schema_id = p.major_id
LEFT JOIN sys.objects AS o ON p.class = 1 AND o.object_id = p.major_id
LEFT JOIN sys.schemas AS os ON os.schema_id = o.schema_id
LEFT JOIN sys.types AS ty ON p.class = 6 AND ty.user_type_id = p.major_id
LEFT JOIN sys.schemas AS ts ON ts.schema_id = ty.schema_id
LEFT JOIN sys.xml_schema_collections AS x ON p.class = 10 AND x.xml_collection_id = p.major_id
LEFT JOIN sys.schemas AS xs ON xs.schema_id = x.schema_id
WHERE COALESCE(ss.name,os.name,ts.name,xs.name) IN (@Schema1,@Schema2)
ORDER BY SchemaName,EntityName,Grantee,p.permission_name;

-- 15. Database-wide permissions and role membership: review, do not
-- blindly reproduce grants or principals. Fixed-role implicit rights
-- and server-level rights are not enumerated by these queries.
SELECT USER_NAME(grantee_principal_id) AS Grantee,
       state_desc,permission_name
FROM sys.database_permissions WHERE class = 0
ORDER BY Grantee,permission_name;

SELECT USER_NAME(role_principal_id) AS RoleName,
       USER_NAME(member_principal_id) AS MemberName
FROM sys.database_role_members
ORDER BY RoleName,MemberName;

-- 16. Generate exact-count statements for later authorized validation.
-- These statements are returned as text, NOT executed.
-- COUNT_BIG can scan large tables, block, or be filtered by RLS.
-- Run only against an approved consistent source/target under suitable permissions.
SELECT s.name AS SchemaName,t.name AS TableName,
       N'SELECT COUNT_BIG(*) AS ExactRows FROM ' + QUOTENAME(s.name)
       + N'.' + QUOTENAME(t.name) + N';' AS CountStatement
FROM sys.tables AS t JOIN sys.schemas AS s ON s.schema_id = t.schema_id
WHERE s.name IN (@Schema1,@Schema2)
ORDER BY s.name,t.name;

-- Further DBA review: incoming references from other databases,
-- extended properties, XML/CLR assemblies, security policies, module
-- signatures, certificates, jobs, filegroups/partition/full-text objects,
-- feature-specific histories and settings, permissions and effective rights.
-- This inventory is intentionally read-only and not exhaustive.
