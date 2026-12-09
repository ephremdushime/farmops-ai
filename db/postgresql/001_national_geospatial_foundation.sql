-- FarmOps AI: National geospatial foundation (PostgreSQL + PostGIS)
-- Proposed schema only. Not yet wired into the Flask/SQLite application.
-- Apply through a versioned migration after PostGIS deployment and review.
BEGIN;

CREATE EXTENSION IF NOT EXISTS postgis;

CREATE TABLE IF NOT EXISTS data_sources (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    source_code text NOT NULL UNIQUE,
    name text NOT NULL,
    provider text NOT NULL,
    source_type text NOT NULL CHECK (source_type IN (
        'government', 'cadastral', 'field', 'satellite', 'model', 'research', 'other'
    )),
    licence_or_terms text,
    source_url text,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS ingestion_runs (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    data_source_id uuid NOT NULL REFERENCES data_sources(id),
    started_at timestamptz NOT NULL DEFAULT now(),
    completed_at timestamptz,
    status text NOT NULL CHECK (status IN ('queued', 'running', 'succeeded', 'failed', 'partial')),
    source_version text,
    processing_version text,
    checksum text,
    records_received integer NOT NULL DEFAULT 0 CHECK (records_received >= 0),
    records_accepted integer NOT NULL DEFAULT 0 CHECK (records_accepted >= 0),
    records_rejected integer NOT NULL DEFAULT 0 CHECK (records_rejected >= 0),
    error_summary text,
    CHECK (completed_at IS NULL OR completed_at >= started_at)
);

CREATE TABLE IF NOT EXISTS administrative_areas (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    area_code text NOT NULL,
    name text NOT NULL,
    level text NOT NULL CHECK (level IN ('country', 'province', 'district', 'sector', 'cell', 'village')),
    parent_id uuid REFERENCES administrative_areas(id),
    boundary geometry(MultiPolygon, 4326) NOT NULL,
    data_source_id uuid REFERENCES data_sources(id),
    ingestion_run_id uuid REFERENCES ingestion_runs(id),
    valid_from date,
    valid_to date,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (level, area_code),
    CHECK (ST_IsValid(boundary)),
    CHECK (valid_to IS NULL OR valid_from IS NULL OR valid_to >= valid_from)
);

CREATE INDEX IF NOT EXISTS idx_admin_areas_parent ON administrative_areas(parent_id);
CREATE INDEX IF NOT EXISTS idx_admin_areas_boundary ON administrative_areas USING GIST(boundary);

CREATE TABLE IF NOT EXISTS land_parcels (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    internal_code text NOT NULL UNIQUE,
    external_reference text,
    administrative_area_id uuid NOT NULL REFERENCES administrative_areas(id),
    boundary geometry(MultiPolygon, 4326) NOT NULL,
    mapping_status text NOT NULL DEFAULT 'unverified'
        CHECK (mapping_status IN ('unverified', 'field_mapped', 'source_verified', 'disputed', 'retired')),
    source_type text NOT NULL
        CHECK (source_type IN ('authoritative', 'field_mapped', 'satellite_digitized', 'imported', 'unknown')),
    data_source_id uuid REFERENCES data_sources(id),
    ingestion_run_id uuid REFERENCES ingestion_runs(id),
    valid_from date NOT NULL DEFAULT CURRENT_DATE,
    valid_to date,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (ST_IsValid(boundary)),
    CHECK (NOT ST_IsEmpty(boundary)),
    CHECK (valid_to IS NULL OR valid_to >= valid_from)
);

CREATE INDEX IF NOT EXISTS idx_land_parcels_admin ON land_parcels(administrative_area_id);
CREATE INDEX IF NOT EXISTS idx_land_parcels_boundary ON land_parcels USING GIST(boundary);
CREATE INDEX IF NOT EXISTS idx_land_parcels_status ON land_parcels(mapping_status);

CREATE TABLE IF NOT EXISTS cultivation_units (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    parcel_id uuid NOT NULL REFERENCES land_parcels(id),
    unit_code text NOT NULL,
    boundary geometry(MultiPolygon, 4326) NOT NULL,
    cultivation_status text NOT NULL DEFAULT 'unknown'
        CHECK (cultivation_status IN ('cultivated', 'fallow', 'not_cultivated', 'mixed', 'unknown')),
    data_source_id uuid REFERENCES data_sources(id),
    ingestion_run_id uuid REFERENCES ingestion_runs(id),
    valid_from date NOT NULL DEFAULT CURRENT_DATE,
    valid_to date,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (parcel_id, unit_code, valid_from),
    CHECK (ST_IsValid(boundary)),
    CHECK (NOT ST_IsEmpty(boundary)),
    CHECK (valid_to IS NULL OR valid_to >= valid_from)
);

CREATE INDEX IF NOT EXISTS idx_cultivation_units_parcel ON cultivation_units(parcel_id);
CREATE INDEX IF NOT EXISTS idx_cultivation_units_boundary ON cultivation_units USING GIST(boundary);

CREATE TABLE IF NOT EXISTS crop_catalogue (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    crop_code text NOT NULL UNIQUE,
    common_name text NOT NULL,
    scientific_name text,
    crop_group text,
    is_active boolean NOT NULL DEFAULT true,
    data_source_id uuid REFERENCES data_sources(id),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS agricultural_seasons (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    season_code text NOT NULL,
    name text NOT NULL,
    season_year integer NOT NULL,
    start_date date NOT NULL,
    end_date date NOT NULL,
    UNIQUE (season_code, season_year),
    CHECK (end_date >= start_date)
);

CREATE TABLE IF NOT EXISTS crop_cycles (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    cultivation_unit_id uuid NOT NULL REFERENCES cultivation_units(id),
    crop_id uuid NOT NULL REFERENCES crop_catalogue(id),
    season_id uuid NOT NULL REFERENCES agricultural_seasons(id),
    cropping_system text NOT NULL DEFAULT 'sole'
        CHECK (cropping_system IN ('sole', 'intercrop', 'mixed', 'relay', 'other')),
    area_share numeric(6,5) NOT NULL,
    planting_date date,
    planting_date_precision text NOT NULL DEFAULT 'unknown'
        CHECK (planting_date_precision IN ('exact', 'week', 'month', 'estimated', 'unknown')),
    expected_harvest_start date,
    expected_harvest_end date,
    cycle_status text NOT NULL DEFAULT 'planned'
        CHECK (cycle_status IN ('planned', 'planted', 'growing', 'harvested', 'failed', 'abandoned', 'unknown')),
    evidence_status text NOT NULL DEFAULT 'unverified'
        CHECK (evidence_status IN ('unverified', 'field_verified', 'satellite_supported', 'disputed', 'rejected')),
    confidence numeric(5,4) CHECK (confidence IS NULL OR confidence BETWEEN 0 AND 1),
    data_source_id uuid REFERENCES data_sources(id),
    ingestion_run_id uuid REFERENCES ingestion_runs(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (area_share > 0 AND area_share <= 1),
    CHECK (cropping_system <> 'sole' OR area_share = 1.0),
    UNIQUE (cultivation_unit_id, crop_id, season_id),
    CHECK (expected_harvest_end IS NULL OR expected_harvest_start IS NULL
           OR expected_harvest_end >= expected_harvest_start)
);

CREATE INDEX IF NOT EXISTS idx_crop_cycles_unit_season ON crop_cycles(cultivation_unit_id, season_id);
CREATE INDEX IF NOT EXISTS idx_crop_cycles_crop ON crop_cycles(crop_id);

CREATE TABLE IF NOT EXISTS growth_stage_events (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    crop_cycle_id uuid NOT NULL REFERENCES crop_cycles(id),
    stage_code text NOT NULL,
    observed_at timestamptz NOT NULL,
    observed_by text,
    observation_method text NOT NULL
        CHECK (observation_method IN ('field_visit', 'farmer_report', 'satellite_model', 'other')),
    verification_status text NOT NULL DEFAULT 'unreviewed'
        CHECK (verification_status IN ('unreviewed', 'verified', 'disputed', 'rejected', 'superseded')),
    confidence numeric(5,4) CHECK (confidence IS NULL OR confidence BETWEEN 0 AND 1),
    notes text,
    data_source_id uuid REFERENCES data_sources(id),
    ingestion_run_id uuid REFERENCES ingestion_runs(id),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_growth_events_cycle_date ON growth_stage_events(crop_cycle_id, observed_at DESC);

CREATE TABLE IF NOT EXISTS field_observations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    parcel_id uuid REFERENCES land_parcels(id),
    cultivation_unit_id uuid REFERENCES cultivation_units(id),
    observed_at timestamptz NOT NULL,
    observation_type text NOT NULL,
    method text NOT NULL CHECK (method IN ('field_visit', 'farmer_report', 'extension_report', 'other')),
    verification_status text NOT NULL DEFAULT 'unreviewed'
        CHECK (verification_status IN ('unreviewed', 'verified', 'disputed', 'rejected', 'superseded')),
    observed_geometry geometry(Geometry, 4326),
    notes text,
    data_source_id uuid REFERENCES data_sources(id),
    ingestion_run_id uuid REFERENCES ingestion_runs(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (parcel_id IS NOT NULL OR cultivation_unit_id IS NOT NULL),
    CHECK (observed_geometry IS NULL OR ST_IsValid(observed_geometry))
);

CREATE INDEX IF NOT EXISTS idx_field_observations_parcel ON field_observations(parcel_id);
CREATE INDEX IF NOT EXISTS idx_field_observations_unit ON field_observations(cultivation_unit_id);
CREATE INDEX IF NOT EXISTS idx_field_observations_geometry ON field_observations USING GIST(observed_geometry);

CREATE TABLE IF NOT EXISTS satellite_observations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    parcel_id uuid REFERENCES land_parcels(id),
    cultivation_unit_id uuid REFERENCES cultivation_units(id),
    data_source_id uuid NOT NULL REFERENCES data_sources(id),
    ingestion_run_id uuid REFERENCES ingestion_runs(id),
    acquired_at timestamptz NOT NULL,
    sensor text NOT NULL,
    product_id text,
    processing_level text,
    cloud_fraction numeric(5,4) CHECK (cloud_fraction IS NULL OR cloud_fraction BETWEEN 0 AND 1),
    ndvi numeric(8,6),
    evi numeric(8,6),
    other_metrics jsonb NOT NULL DEFAULT '{}'::jsonb,
    quality_status text NOT NULL DEFAULT 'unreviewed'
        CHECK (quality_status IN ('good', 'degraded', 'cloud_contaminated', 'invalid', 'unreviewed')),
    footprint geometry(MultiPolygon, 4326),
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (parcel_id IS NOT NULL OR cultivation_unit_id IS NOT NULL),
    CHECK (footprint IS NULL OR ST_IsValid(footprint))
);

CREATE INDEX IF NOT EXISTS idx_satellite_obs_parcel_date ON satellite_observations(parcel_id, acquired_at DESC);
CREATE INDEX IF NOT EXISTS idx_satellite_obs_unit_date ON satellite_observations(cultivation_unit_id, acquired_at DESC);
CREATE INDEX IF NOT EXISTS idx_satellite_obs_footprint ON satellite_observations USING GIST(footprint);

CREATE TABLE IF NOT EXISTS parcel_land_use_assessments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    parcel_id uuid REFERENCES land_parcels(id),
    cultivation_unit_id uuid REFERENCES cultivation_units(id),
    assessed_at timestamptz NOT NULL,
    valid_from date,
    valid_to date,
    land_use_class text NOT NULL
        CHECK (land_use_class IN ('cultivated', 'fallow', 'pasture', 'forest', 'built_up', 'water', 'wetland', 'other', 'unknown')),
    method text NOT NULL
        CHECK (method IN ('field_verified', 'satellite_classification', 'manual_digitization', 'official_import', 'model_inference', 'other')),
    verification_status text NOT NULL DEFAULT 'unreviewed'
        CHECK (verification_status IN ('unreviewed', 'verified', 'disputed', 'rejected', 'superseded')),
    confidence numeric(5,4) CHECK (confidence IS NULL OR confidence BETWEEN 0 AND 1),
    model_version text,
    data_source_id uuid REFERENCES data_sources(id),
    ingestion_run_id uuid REFERENCES ingestion_runs(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK ((parcel_id IS NOT NULL) <> (cultivation_unit_id IS NOT NULL)),
    CHECK (valid_to IS NULL OR valid_from IS NULL OR valid_to >= valid_from)
);

CREATE INDEX IF NOT EXISTS idx_land_use_parcel_date ON parcel_land_use_assessments(parcel_id, assessed_at DESC);
CREATE INDEX IF NOT EXISTS idx_land_use_unit_date ON parcel_land_use_assessments(cultivation_unit_id, assessed_at DESC);

COMMIT;
