# Routes API (V19)

Requires V18 and V19 in both databases. Existing session and CSRF rules apply.

- `GET /api/users/{userId}/routes`: reconcile confirmed steps and return a coherent snapshot.
- `PUT /api/users/{userId}/routes/selected/{routeId}`: select a published route, no request body; returns the same snapshot. Requires CSRF. Before switching, the server settles all known step totals on the old route. The client must finish Health Connect reading and flush pending daily steps before issuing this request. Do not queue selections offline. Serialize selection and snapshot requests; after an ambiguous response, fetch current selection before deciding whether to retry.
- Existing daily steps PUT response is unchanged. Route reconciliation occurs in the same transaction as steps and resource accrual.

Snapshot fields: `selectedRouteId`, `stepLengthCm`, `routes`, `points`, `days`.
`routes` includes published catalog metadata and each user's `selected`, `creditedSteps`, `distanceCm` (exact centimeters), `progressDistance` (km), `status` (`unlocked`, `in_progress`, `completed`), `startedAt`, `completedAt`. `points` contains `routeId`, `pointOrder`, normalized `positionX`, `positionY`, `pathGeometry` (ordered intermediate `{x,y}` coordinates from previous point), `distanceFromStart` (km), `unlockedAt` (null until confirmed), `description`, `imageUrl` (both withheld until confirmed). `days` contains global `stepDate`, `processedSteps` pairs, not per-route totals. All arrays belong to the same snapshot.

Offline projection for the selected, unfinished route: add only `max(localDailySteps - processedSteps, 0)` per local day (missing day baseline = 0), multiply by `stepLengthCm` and add to confirmed `distanceCm`; cap at totalDistance × 100000, then truncate to whole meters for display. A completed route stays completed. Use local thresholds to allow provisional diary access; the first point has confirmed content, other points currently have names only. Future offline diary content will need packaged assets or a separate catalog policy. Do not send projected distance or unlocked points to the server. Cache snapshots by account and replace after successful sync; never mix a new selection with an old baseline.

New accounts initialize on registration; existing accounts initialize on login, route/achievement request or step sync. Historical daily totals are credited once. Late increments after selection belong to the currently selected route. Surplus after completion is consumed in the global watermark and cannot transfer. Confirmed visits use server processing time, not historical walk time. No direct reward is granted; existing achievement rules count completed main routes.

V19 preserves the previously published progressDistance in centimeters. Only unprocessed increments use the new 65 cm step length. Old cached snapshots use their published distance as a temporary baseline until refreshed. Deploy backend and mobile together. The server scans daily history for reconciliation; optimization may be needed for very large histories.
