-- Reference queries for national area metrics.
-- These are query patterns, not production API endpoints. Bind season_id/date parameters
-- from the application; never concatenate untrusted SQL fragments.

-- 1) Mapped parcel footprint, rolled up through the administrative hierarchy.
-- This measures unique parcel geometries assigned to each area; it is NOT cultivated area.
WITH RECURSIVE parcel_area AS (
    SELECT p.id AS parcel_id,
           p.administrative_area_id AS area_id,
           ST_Area(p.boundary::geography) / 10000.0 AS area_ha
      FROM land_parcels p
     WHERE p.mapping_status <> 'retired'
       AND p.valid_from <= CURRENT_DATE
       AND (p.valid_to IS NULL OR p.valid_to >= CURRENT_DATE)
),
area_ancestors AS (
    SELECT pa.parcel_id, pa.area_ha, a.id AS area_id, a.parent_id, a.level
      FROM parcel_area pa
      JOIN administrative_areas a ON a.id = pa.area_id
    UNION ALL
    SELECT aa.parcel_id, aa.area_ha, parent.id, parent.parent_id, parent.level
      FROM area_ancestors aa
      JOIN administrative_areas parent ON parent.id = aa.parent_id
)
SELECT a.level, a.area_code, a.name,
       SUM(DISTINCT aa.area_ha) AS mapped_parcel_area_ha
  FROM area_ancestors aa
  JOIN administrative_areas a ON a.id = aa.area_id
 GROUP BY a.level, a.area_code, a.name
 ORDER BY a.level, a.name;

-- NOTE: SUM(DISTINCT area_ha) is NOT safe when two parcels have equal area.
-- Production implementation must aggregate by parcel_id and area_id without
-- multiplying rows. Use the following corrected pattern instead.

WITH RECURSIVE parcel_area AS (
    SELECT p.id AS parcel_id,
           p.administrative_area_id AS area_id,
           ST_Area(p.boundary::geography) / 10000.0 AS area_ha
      FROM land_parcels p
     WHERE p.mapping_status <> 'retired'
       AND p.valid_from <= CURRENT_DATE
       AND (p.valid_to IS NULL OR p.valid_to >= CURRENT_DATE)
),
area_ancestors AS (
    SELECT pa.parcel_id, pa.area_ha, a.id AS area_id, a.parent_id, a.level
      FROM parcel_area pa
      JOIN administrative_areas a ON a.id = pa.area_id
    UNION ALL
    SELECT aa.parcel_id, aa.area_ha, parent.id, parent.parent_id, parent.level
      FROM area_ancestors aa
      JOIN administrative_areas parent ON parent.id = aa.parent_id
)
SELECT a.level, a.area_code, a.name,
       SUM(aa.area_ha) AS mapped_parcel_area_ha
  FROM area_ancestors aa
  JOIN administrative_areas a ON a.id = aa.area_id
 GROUP BY a.level, a.area_code, a.name
 ORDER BY a.level, a.name;

-- 2) Cultivated cultivation-unit area by crop and season.
-- Each crop cycle has an explicit area_share; sole crop = 1.0 and mixed crops
-- allocate a share of the cultivation unit. The trigger in migration 002 keeps
-- shares within a unit/season at or below 1.0.
SELECT s.season_code, s.season_year, c.crop_code, c.common_name,
       SUM(ST_Area(u.boundary::geography) / 10000.0 * cc.area_share) AS crop_area_ha
  FROM crop_cycles cc
  JOIN cultivation_units u ON u.id = cc.cultivation_unit_id
  JOIN crop_catalogue c ON c.id = cc.crop_id
  JOIN agricultural_seasons s ON s.id = cc.season_id
 WHERE cc.season_id = :season_id
   AND u.cultivation_status = 'cultivated'
   AND u.valid_from <= CURRENT_DATE
   AND (u.valid_to IS NULL OR u.valid_to >= CURRENT_DATE)
 GROUP BY s.season_code, s.season_year, c.crop_code, c.common_name
 ORDER BY crop_area_ha DESC;

-- 3) Current cultivated area by administrative area, rolled up to all ancestors.
WITH RECURSIVE active_units AS (
    SELECT u.id AS unit_id, p.administrative_area_id AS area_id,
           ST_Area(u.boundary::geography) / 10000.0 AS area_ha
      FROM cultivation_units u
      JOIN land_parcels p ON p.id = u.parcel_id
     WHERE u.cultivation_status = 'cultivated'
       AND u.valid_from <= CURRENT_DATE
       AND (u.valid_to IS NULL OR u.valid_to >= CURRENT_DATE)
       AND p.mapping_status <> 'retired'
),
area_ancestors AS (
    SELECT au.unit_id, au.area_ha, a.id AS area_id, a.parent_id, a.level
      FROM active_units au
      JOIN administrative_areas a ON a.id = au.area_id
    UNION ALL
    SELECT aa.unit_id, aa.area_ha, parent.id, parent.parent_id, parent.level
      FROM area_ancestors aa
      JOIN administrative_areas parent ON parent.id = aa.parent_id
)
SELECT a.level, a.area_code, a.name,
       SUM(aa.area_ha) AS cultivated_area_ha
  FROM area_ancestors aa
  JOIN administrative_areas a ON a.id = aa.area_id
 GROUP BY a.level, a.area_code, a.name
 ORDER BY a.level, a.name;

-- Always pair these figures with mapped parcel/unit counts and unknown/unmapped
-- coverage. A mapped subset is not automatically a statistically representative
-- estimate of the country's total cultivated land.
