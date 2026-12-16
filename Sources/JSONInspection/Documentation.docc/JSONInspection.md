# ``JSONInspection``

Choose exact observations, complete structural views or an explicitly configured read-only store.

## Overview

Import JSONInspection separately from JSON. Choose the smallest operation:

| Task | Owner | Evidence |
| --- | --- | --- |
| Observe array rows | ``JSONShapeInspector`` | Explicit row coverage; no inferred schema |
| Capture source structure | ``JSONStructuralSnapshotBuilder`` | Complete snapshot, source-local ordinals |
| Select a tree, table, set or matrix | Checked projection types | Distinct structural admission; not numeric inference from shape |
| Build and query a directed graph | ``JSONGraphProjection`` | Complete validated graph, source-edge order |
| Traverse many nodes in DFS preorder | ``JSONTraversal`` | Typed hits, explicit coverage and completion |
| Read ordered paths or follow declared references | ``JSONInspectionBatch`` / ``JSONConfiguredStore`` | Bounded results, explicit source/owner binding |

Every operation retains exact keys and numbers. Sampling does not exempt any
source from admission. A replacement root drops obsolete spans; earlier views
retain their original immutable source. Later queries use independent budgets;
logical retention is not process RSS. Use <doc:Navigation> for traversal without a
structural overlay, or Pointer for one known value.

## Topics

### Developer tasks

- <doc:DeveloperTasks>

### Traverse

- <doc:Navigation>
- <doc:Traversal>

### Inspect an array

- <doc:ArrayEvidence>
- ``JSONShapeInspector``
- ``JSONShapeSampling``
- ``JSONShapeArrayEvidence``

### Interpret the evidence

- ``JSONShapeRowCoverage``
- ``JSONShapeKindCounts``
- ``JSONColumnObservation``
- ``JSONShapeInspectionFailure``

### Capture complete source structure

- <doc:StructuralSnapshots>
- ``JSONStructuralSnapshotBuilder``
- ``JSONStructuralSnapshot``
- ``JSONStructuralRecord``
- ``JSONStructuralSnapshotFailure``

### Use complete structural projections

- <doc:StructuralProjections>
- ``JSONTreeProjection``
- ``JSONSparseTableProjection``
- ``JSONProjectionFailure``

### Use exact set and numeric shape views

- <doc:ExactProjections>
- ``JSONStructuralSetProjection``
- ``JSONNumericMatrixProjection``
- ``JSONP2ProjectionFailure``

### Historical design scope

- <doc:GraphExperiment>

### Source-bound directed graphs

- <doc:SourceBoundGraphs>
- ``JSONGraphProfile``
- ``JSONGraphProjection``
- ``JSONGraphFailure``

### Bounded structural workflows

- <doc:BoundedWorkflows>
- <doc:BoundedWorkflowRecipes>
- ``JSONInspectionBatch``
- ``JSONInspectionBatchFailure``
- ``JSONStoreBuilder``
- ``JSONConfiguredStore``
- ``JSONStoreProfile``
- ``JSONStoreIDKind``
- ``JSONStoreRecordID``
- ``JSONStoreCaps``
- ``JSONStoreFollowLimits``
- ``JSONStorePosition``
- ``JSONStoreFailure``
- ``JSONStoreFailurePhase``
- ``JSONStoreCapacity``
