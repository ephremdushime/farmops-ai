# FarmOps AI — National Agricultural Intelligence Architecture

**Status:** Approved development direction  
**Target geography:** Rwanda  
**Spatial resolution:** Individual land parcel, with administrative roll-ups  
**Priority:** Land-use mapping and crop monitoring together  
**Branch:** `feature/national-land-intelligence`

## 1. Product objective

Evolve the existing FarmOps AI field-intelligence prototype into a national agricultural geospatial intelligence platform. The system should support evidence-based monitoring of agricultural land, crop distribution, crop development, and agricultural planning.

The platform must distinguish observed facts, verified field records, satellite-derived estimates, model inferences, and unknown values. A map must never imply parcel-level certainty when the source only supports district-level estimates.

## 2. Core spatial hierarchy

Administrative hierarchy:
- Country
- Province
- District
- Sector
- Cell
- Village

Agricultural hierarchy:
- **Land parcel:** a mapped land holding or contiguous land unit. It is not assumed to equal a cadastral/legal parcel unless authoritative cadastral data establishes that relationship.
- **Cultivation unit:** a non-overlapping mapped sub-area within a parcel that can be independently cultivated or monitored.
- **Crop cycle:** a crop or crop mixture grown in a cultivation unit during a defined agricultural season.
- **Observation:** a time-stamped field or remote-sensing observation associated with a parcel, cultivation unit, or larger administrative area.

A parcel may contain multiple cultivation units. A cultivation unit may have sequential crop cycles over time. Intercropping or mixed cropping must be represented explicitly rather than forcing a single crop label.

## 3. Data model

### AdministrativeArea
Stores authoritative administrative boundary geometry and stable codes. Each area has a level, parent, source, validity dates, and geometry. Do not hard-code current district counts or names in application logic; boundaries and administrative structures can change.

### LandParcel
Stores an internal stable identifier, polygon geometry, administrative assignment, mapping status, source provenance, and effective dates. An external cadastral reference is optional and must only be stored when lawfully supplied by an authoritative source.

### CultivationUnit
Stores a polygon within a parcel, its measured area, cultivation status, and validity period. Units within one parcel must not overlap in area for the same effective period. Area is calculated from geometry using an appropriate geodesic measurement, not from a user-entered estimate.

### Crop
A controlled catalogue with crop code, common names, scientific name where appropriate, crop group, and active status. Crop names and codes must be configurable and sourced from an agreed national taxonomy.

### AgriculturalSeason
Stores season code, name, start/end dates, and season-year. Dates must be configurable; do not assume one universal planting calendar across all crops or districts.

### CropCycle
Associates a cultivation unit with an agricultural season, crop, planting estimate/date, expected harvest window, cropping system, status, and evidence confidence. Support more than one crop in a unit only through explicit mixed/intercrop records with area shares or another documented representation.

### GrowthStageEvent
An append-only, time-stamped stage observation for a crop cycle. Use a configurable crop-specific stage vocabulary (e.g. land preparation, planted, emergence, vegetative, flowering, fruit/grain development, maturity, harvested). Stage is an observation, not an assumed continuous truth.

### FieldObservation
Records who/what source observed which feature, when, where, method, evidence, verification state, and the spatial level to which the observation applies. Field observations may be submitted by authorized officers and should retain an audit trail.

### SatelliteObservation
Stores imagery source, acquisition date, footprint, processing level, cloud/quality indicators, indices such as NDVI/EVI, derived class, algorithm/model version, and provenance. Keep source measurements separate from interpretations.

### ParcelLandUseAssessment
Stores a time-bounded classification for a parcel or cultivation unit, such as cultivated, fallow, pasture, built-up, water, forest, or unknown; includes method, confidence, source, model version, and review state.

### DataSource / DataIngestionRun
Maintains lineage for authoritative boundaries, field uploads, satellite scenes, model outputs, and imported statistical datasets. Record licence/terms, provider, retrieval date, processing version, and checksums where available.

## 4. Evidence and confidence policy

Every displayed spatial fact must carry:
- Spatial scope: parcel, cultivation unit, or administrative area.
- Effective/observation date and ingestion date.
- Evidence type: authoritative, field-verified, satellite-derived, model-inferred, statistical estimate, or unknown.
- Verification state: unreviewed, verified, disputed, rejected, superseded.
- Source and model/algorithm version where applicable.
- Confidence or quality measure with documented meaning; never label a heuristic linkage score as probability.

Unknown must remain a valid value. Do not fill gaps with AI-generated certainty. Aggregates must expose coverage and confidence alongside totals.

## 5. National indicators and aggregation rules

The national dashboard should calculate:
- Total mapped land area.
- Total mapped agricultural/cultivated area.
- Cultivated area by crop and agricultural season.
- Cultivated area by province, district, sector, cell, and parcel.
- Area by land-use class, including fallow and unknown.
- Crop stage distribution for a selected date/season.
- Change in land use and crop distribution over time.
- Coverage: mapped area divided by a clearly defined eligible reference area.
- Evidence quality: share field-verified, satellite-derived, inferred, disputed, and unknown.

Do not call mapped coverage "national cultivated land" unless the data are sufficiently complete and representative. Label estimates and measured totals distinctly.

Avoid double counting: calculate land area from non-overlapping cultivation units for crop totals; parcel totals are unique parcel geometries; mixed-crop area must use explicit area shares or report the mixed area separately. Never sum overlapping satellite scene footprints as land area.

## 6. Technical architecture

### Existing application
Retain the existing Flask application, field reporting, verification, authentication, audit trail, and AI-assisted case workflow. Do not rewrite the working prototype as part of the first geospatial milestone.

### Geospatial persistence
Use PostgreSQL + PostGIS as the target authoritative geospatial database. Keep SQLite for existing lightweight tests and local prototype workflows until a deliberate database adapter/migration project is completed. The SQL schema in `db/postgresql/001_national_geospatial_foundation.sql` is the proposed PostgreSQL/PostGIS foundation; it is not yet wired into Flask.

### Geospatial services
Introduce a modular service layer for:
- Administrative boundary lookup and spatial assignment.
- Parcel and cultivation-unit geometry validation.
- Area measurement and non-overlapping aggregation.
- Crop-cycle and growth-stage timelines.
- Satellite ingestion and vegetation-index processing.
- Provenance, verification, and confidence.
- Map-ready GeoJSON/vector-tile APIs.

### Remote sensing
Begin with Sentinel-2 time series and a reproducible processing pipeline. Evaluate Google Earth Engine or another compliant processing environment after confirming access, data terms, operational costs, and hosting requirements. Calculate indices such as NDVI/EVI as supporting signals, not direct proof of crop identity or growth stage. Cloud cover, mixed pixels, crop calendars, terrain, intercropping, and resolution limit interpretation.

### User interfaces
Build the parcel map with filters for season, crop, land-use class, growth stage, evidence source, and verification status. Parcel detail should show geometry, area, crop-cycle timeline, observations, satellite time series, and source provenance. Administrative dashboards should roll up parcel-level records with coverage and confidence disclosures.

## 7. API contract direction

Proposed resource families:
- `/api/v1/administrative-areas`
- `/api/v1/parcels`
- `/api/v1/parcels/{parcel_id}`
- `/api/v1/parcels/{parcel_id}/cultivation-units`
- `/api/v1/crop-cycles`
- `/api/v1/crop-cycles/{cycle_id}/growth-events`
- `/api/v1/observations`
- `/api/v1/land-use/summary`
- `/api/v1/crops/summary`
- `/api/v1/map/parcel-features`

All spatial endpoints must enforce role-based access, geometry limits, pagination, bounding-box filters, and rate limits. GeoJSON output should declare WGS84 longitude/latitude coordinates (EPSG:4326). Large national layers should later use vector tiles rather than returning every polygon in one response.

## 8. Privacy, governance, and security

- Do not make farmer names, phone numbers, national IDs, or household details part of the public geospatial layer.
- Separate any necessary personal/tenure records from parcel geometry and apply stricter access controls.
- Do not infer land ownership from observed cultivation.
- Record who changed a parcel boundary or verified a crop record.
- Keep raw imagery references and processing lineage.
- Respect source licensing, government data-sharing agreements, and imagery terms.
- Use synthetic data for development until lawful datasets and approvals are in place.

## 9. Delivery sequence

### Milestone 0 — Repository and architecture baseline
- Preserve existing `main`.
- Create a feature branch from the verified current `main`.
- Document spatial hierarchy, entities, confidence, aggregation, and technical boundaries.
- Add a versioned PostGIS schema proposal.

### Milestone 1 — Geospatial data foundation
- Confirm administrative boundary source and licence.
- Establish PostGIS environment and schema migrations.
- Import verified administrative boundaries.
- Implement parcel and cultivation-unit CRUD/validation.
- Implement geodesic area calculations and spatial indexes.
- Add synthetic parcel fixtures and automated geometry/area tests.

### Milestone 2 — Parcel map vertical slice
- Render parcel polygons and administrative boundaries.
- Add parcel search, filters, detail panel, and GeoJSON API.
- Display provenance, mapped status, and uncertainty.
- Verify aggregation does not double count.

### Milestone 3 — Crop and season registry
- Agree crop taxonomy and Rwanda agricultural season calendar from authoritative sources.
- Implement crop cycles, mixed cropping, and growth-stage event history.
- Add field officer capture and verification workflows.

### Milestone 4 — Satellite monitoring
- Build imagery ingestion and cloud/quality filtering.
- Calculate time-series vegetation indicators.
- Validate crop classification and stage estimates against ground-truth samples.
- Publish model version, validation metrics, and uncertainty.

### Milestone 5 — National decision intelligence
- National and administrative dashboards.
- Seasonal crop distribution and cultivated-area estimates.
- Change detection, reporting, and planning exports.
- Data completeness and quality monitoring.

## 10. Acceptance criteria for the first working parcel release

1. A parcel can be created with a valid polygon and assigned to a verified administrative area.
2. A parcel can contain multiple cultivation units.
3. Invalid, self-intersecting, or out-of-bounds geometry is rejected or sent for review.
4. Cultivation units cannot overlap within the same parcel and effective period.
5. Areas are computed from geometry and displayed in hectares.
6. Crop cycles can be associated with a unit and season without changing parcel identity.
7. Field and satellite evidence are distinguishable.
8. Every displayed crop/land-use classification has a date, source, and verification state.
9. National and district summaries expose mapped coverage and unknown area.
10. Existing FarmOps AI workflows and tests remain unchanged and passing.

## 11. Explicit non-goals for the first release

- Claiming complete national parcel coverage before authoritative data are available.
- Treating satellite NDVI as definitive crop identification.
- Predicting yields without local training/validation data.
- Publishing individual farmer identities or ownership claims.
- Replacing existing case-intelligence workflows.
- Building a nationwide operational system before data agreements, validation, and security review.


## 12. Rwanda data acquisition strategy

Start with authoritative data discovery and agreements, not scraping or assuming parcel data are openly reusable.

### Priority source register

1. **Rwanda Geospatial Data Portal — Rwanda Space Agency:** https://geospatial.space.gov.rw/  
   Primary discovery point for published national geospatial datasets and requests for unpublished datasets. Catalogue metadata, geographic coverage, source institution, access method, and licence before ingestion.

2. **National Land Authority — Land Use and Mapping:** https://www.lands.rw/land-use-and-mapping  
   Key institutional route for Rwanda Spatial Data Infrastructure, land-use/development master plans, topographic/thematic mapping, and cadastral-survey information. Seek formal clarification on parcel boundary data, permitted use, update frequency, and redistribution rights.

3. **NISR Seasonal Agricultural Survey:** https://statistics.gov.rw/statistical-publications/agriculture-environment/  
   Use published seasonal and annual estimates, tables, and approved microdata as statistical benchmarks for crop area, land use, production, and survey methodology. The survey is sample-based (for example, the 2026 Season A release reports 1,200 survey segments across districts); it is not a complete parcel register and must not be used to assign a crop label to every parcel.

4. **NISR microdata catalogue:** https://microdata.statistics.gov.rw/  
   Review study documentation, sampling design, variable definitions, and access conditions before using microdata for calibration or validation.

5. **Government thematic GIS services:** discover through the Rwanda Geospatial Data Portal and verify the custodian, vintage, coordinate reference system, completeness, and licence before treating any ArcGIS service as authoritative.

### Data acquisition gate

Before building the production parcel importer, obtain written answers to:
- Which institution is the authoritative custodian for parcel geometry and UPI/cadastral references?
- Is there an approved API, bulk export, or controlled data-sharing mechanism?
- What are the access, storage, processing, publication, and redistribution conditions?
- Which administrative boundary vintage and hierarchy are currently authoritative?
- Can parcel geometries be used for national statistical aggregation and satellite matching?
- What update cadence and correction process apply?

Do not treat a public parcel lookup website as permission to bulk harvest, retain, or republish cadastral data. Do not use historical administrative boundary layers as current without confirmation.

### Satellite and survey roles

Satellite time series are useful for monitoring vegetation dynamics and identifying candidate land-cover/crop patterns. NISR survey estimates are useful for independent aggregate comparison and sampling design. Officer/farmer field observations provide local ground truth. These sources have different spatial support and must remain distinguishable in the provenance model.

The first pilot should select a limited, data-authorized geography and compare parcel/cultivation-unit records against field-verified observations and available NISR district/season benchmarks. National expansion follows only after the methodology is validated.
