-- FarmOps AI: spatial integrity rules for the PostGIS foundation.
-- Apply after 001_national_geospatial_foundation.sql.
-- These checks are intentionally database-enforced so API imports cannot bypass them.

BEGIN;

CREATE OR REPLACE FUNCTION farmops_validate_parcel_geometry()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    admin_boundary geometry(MultiPolygon, 4326);
BEGIN
    SELECT boundary
      INTO admin_boundary
      FROM administrative_areas
     WHERE id = NEW.administrative_area_id;

    IF admin_boundary IS NULL THEN
        RAISE EXCEPTION 'Administrative area % does not exist or has no boundary',
            NEW.administrative_area_id;
    END IF;

    IF NOT ST_CoveredBy(NEW.boundary, admin_boundary) THEN
        RAISE EXCEPTION 'Parcel geometry must be covered by its assigned administrative area';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_parcel_geometry ON land_parcels;
CREATE TRIGGER trg_validate_parcel_geometry
BEFORE INSERT OR UPDATE OF boundary, administrative_area_id
ON land_parcels
FOR EACH ROW
EXECUTE FUNCTION farmops_validate_parcel_geometry();

CREATE OR REPLACE FUNCTION farmops_validate_cultivation_unit_geometry()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    parcel_boundary geometry(MultiPolygon, 4326);
BEGIN
    SELECT boundary
      INTO parcel_boundary
      FROM land_parcels
     WHERE id = NEW.parcel_id;

    IF parcel_boundary IS NULL THEN
        RAISE EXCEPTION 'Parent parcel % does not exist or has no boundary', NEW.parcel_id;
    END IF;

    IF NOT ST_CoveredBy(NEW.boundary, parcel_boundary) THEN
        RAISE EXCEPTION 'Cultivation unit geometry must be covered by its parent parcel';
    END IF;

    IF EXISTS (
        SELECT 1
          FROM cultivation_units other
         WHERE other.parcel_id = NEW.parcel_id
           AND other.id <> NEW.id
           AND daterange(other.valid_from, other.valid_to, '[]')
               && daterange(NEW.valid_from, NEW.valid_to, '[]')
           AND ST_Intersects(other.boundary, NEW.boundary)
           AND ST_Area(ST_Intersection(other.boundary, NEW.boundary)::geography) > 0.01
    ) THEN
        RAISE EXCEPTION 'Cultivation units within the same parcel cannot overlap during overlapping validity periods';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_cultivation_unit_geometry ON cultivation_units;
CREATE TRIGGER trg_validate_cultivation_unit_geometry
BEFORE INSERT OR UPDATE OF parcel_id, boundary, valid_from, valid_to
ON cultivation_units
FOR EACH ROW
EXECUTE FUNCTION farmops_validate_cultivation_unit_geometry();

ALTER TABLE crop_cycles
    ADD CONSTRAINT crop_cycles_mixed_requires_area_share
    CHECK (cropping_system NOT IN ('intercrop', 'mixed') OR area_share IS NOT NULL);

CREATE OR REPLACE FUNCTION farmops_validate_crop_area_share()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    existing_share numeric(8,5);
BEGIN
    IF NEW.area_share IS NULL THEN
        RETURN NEW;
    END IF;

    SELECT COALESCE(SUM(area_share), 0)
      INTO existing_share
      FROM crop_cycles
     WHERE cultivation_unit_id = NEW.cultivation_unit_id
       AND season_id = NEW.season_id
       AND id <> NEW.id;

    IF existing_share + NEW.area_share > 1.00000 THEN
        RAISE EXCEPTION 'Crop area shares for a cultivation unit and season cannot exceed 1.0';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_crop_area_share ON crop_cycles;
CREATE TRIGGER trg_validate_crop_area_share
BEFORE INSERT OR UPDATE OF cultivation_unit_id, season_id, area_share
ON crop_cycles
FOR EACH ROW
EXECUTE FUNCTION farmops_validate_crop_area_share();

COMMIT;
