# PostgreSQL/PostGIS schema

This directory contains the proposed geospatial schema for FarmOps AI's national land-intelligence module.

## Status

- `001_national_geospatial_foundation.sql`: core tables, constraints, and spatial indexes.
- `002_spatial_integrity_rules.sql`: parcel containment, cultivation-unit containment/non-overlap, and crop area-share checks.

These are PostgreSQL/PostGIS migrations for the planned geospatial service. They are **not yet connected to the current Flask application**, which continues to use SQLite for its existing field-intelligence workflow. Do not point the current app at PostgreSQL or run these migrations against production data without first establishing a PostgreSQL connection layer, migration runner, backup, and integration tests.

## Local disposable database

With PostgreSQL and PostGIS installed, create an empty database and apply the migrations in order:

```bash
createdb farmops_geo_dev
psql -v ON_ERROR_STOP=1 -d farmops_geo_dev -f db/postgresql/001_national_geospatial_foundation.sql
psql -v ON_ERROR_STOP=1 -d farmops_geo_dev -f db/postgresql/002_spatial_integrity_rules.sql
```

For a managed PostgreSQL service, ensure the PostGIS extension is available and enabled for the target database. Use a dedicated migration role with extension privileges and a separate least-privilege application role.

## Geometry and area rules

- Geometry storage uses WGS84 (EPSG:4326) for interoperability and GeoJSON.
- Calculate area using PostGIS geography (square metres) or an appropriate local equal-area projection; never calculate hectares by treating longitude/latitude degrees as planar units.
- The database trigger requires parcels to be covered by their assigned administrative boundary.
- The database trigger requires cultivation units to be covered by their parent parcel and rejects positive-area overlaps during overlapping validity periods. Shared boundaries are allowed.
- Mixed/intercropped crop cycles require explicit area shares; their total within a cultivation unit and season cannot exceed 1.0.
- Application services must still validate geometry size/vertex limits, topology, administrative hierarchy, and user permissions before database writes.

## Important limitations before institutional use

1. Administrative boundary and parcel sources must be confirmed with the relevant data custodian, including licence, update cycle, and permitted use.
2. The schema does not prove land ownership or legal tenure.
3. The schema does not yet implement row-level security, full actor identity integration, audit-event retention, vector tiles, or the Flask/PostgreSQL adapter.
4. Validate the SQL against the selected PostgreSQL/PostGIS versions and add automated migration/trigger tests before deployment.
