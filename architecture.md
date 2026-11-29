# Ulendo Architecture

Ulendo uses Flutter and Dart for the Rider and Driver mobile apps. A Melos
workspace contains both apps and their shared Dart packages. Firebase provides
authentication, live ride state, push notifications, and backend functions.

## Flutter application layers

The apps use a layered BLoC architecture with a separation similar to MVC.
Widgets act as the view. BLoCs handle events and emit state. Repositories and
services provide access to data, device capabilities, and external APIs.

```text
User interaction → Widget → BLoC event → Repository or service → External system
UI update        ← Widget ← BLoC state ← Result or stream     ← External system
```

| Layer | Responsibility |
| --- | --- |
| Presentation | Screens and widgets render state and dispatch events. `BlocBuilder` rebuilds UI and `BlocListener` handles UI reactions such as navigation or feedback. |
| Business logic | BLoCs manage feature workflows and state transitions, including authentication, permissions, ride requests, and driver ride progress. |
| Repositories and services | Repositories expose data operations to BLoCs. Services interact with platform plugins, Firebase, or HTTP APIs. |
| Models | Dart types carry data across layers, including locations, ride requests, and notification payloads. |

Each app initializes Firebase and provides its authentication BLoC in
`lib/main.dart`. Each `lib/app_router.dart` defines navigation with GoRouter.
The rider and driver shells construct feature BLoCs and pass in their
dependencies through constructors.

## Flutter state management boundaries

For new or changed workflows, follow
`UI → BLoC/Cubit → Repository → DataSource/service`. Services are the existing
platform/API adapters; do not add pass-through classes solely to satisfy the
layer names. Inject dependencies through constructors. BLoCs/Cubits must not
depend on Flutter UI types, `BuildContext`, or other BLoCs/Cubits. Coordinate
features through shared repository streams or presentation-layer listeners.

Use Freezed unions with sealed roots for all new or changed BLoC/Cubit states
and BLoC events. Use immutable data, Freezed-generated value equality, and
exhaustive state rendering; do not add Equatable or handwritten equality/props.
Add the required Freezed/build_runner dependencies to the owning module when
needed and regenerate code following its generated-file conventions.
Represent mutually exclusive workflow phases as distinct
states, rather than competing loading/error/success flags. States describe
status and data, never navigation or snackbar commands.

Widgets render state and forward input. Keep business validation, coordinate
conversion, request readiness, and asynchronous workflows in the business/data
layers. Local controllers, focus, animations, and pure display formatting remain
presentation concerns. Existing Places/Maps SDK widgets may render and forward
callbacks; this integration does not authorize business logic or repository/API
calls in widgets.

Use `BlocBuilder` for rendering, `BlocListener` for one-time UI reactions, and
`BlocConsumer` when both are needed for the same transition. Prefer `BlocSelector`
for a widget depending on a single field of a complex state. Scope providers to
the nearest feature subtree and dispose owned instances and subscriptions.

Prefer Cubit for simple mutations and Bloc for event traceability or event
transformations; preserve existing feature conventions within unrelated changes.
Choose debounce and concurrency behavior deliberately, prevent duplicate requests
and stale results, handle async/stream failures with user-safe failure states,
and guard emissions after cancellation or closure. Every new BLoC/Cubit needs
`bloc_test` tests with mocked repositories for initial, success, and failure
behavior; changed workflows need relevant regression and concurrency coverage.

## Rider app

The rider presentation layer collects pickup and drop-off locations and
displays trip progress and feedback. Business logic owns the rider workflow,
including requesting a ride and reacting to live trip updates. Repositories
provide access to backend operations and trip data streams.

Trip lifecycle changes should preserve the active trip's identity and keep
displayed progress consistent with backend state. The developer agent chooses
the BLoC names, events, states, and internal structure needed for the feature.
Feature specifications define required behavior and acceptance criteria;
unfinished implementation work belongs in feature handoffs and issue tracking.

## Driver app

Driver business logic coordinates availability, ride offers, and trip
transitions. Repositories and services provide:

- Device location and publication of driver presence and location.
- Access to live ride and driver records.
- Route geometry for map presentation.

Notification handling delivers ride offers and updates to the relevant
workflow. Driver screens display location and route data. The developer agent
chooses component names and internal structure within these layer boundaries.

## Shared packages

- `ulendo_core` provides shared authentication, profile, permissions, and messaging code.
- `ulendo_models` provides shared Dart data models.
- `ulendo_ui` provides themes and design tokens.

## Firebase ride flow

The ride request callable creates a backend-generated ride ID, stores the ride
under `active_rides/{rideId}`, and sets `riderState/{riderId}/activeRideId`.
Matching runs inside that callable, committing the offered ride and driver's
status/assignment in one RTDB root transaction. It requires availability, fresh
location, and a healthy connection; FCM is sent after the assignment commits.

Driver commands advance accepted, arrived, in-progress, and completed phases.
Completion writes Firestore history before removing the live ride and both
participants' pointers and returning the driver to available. Apps follow saved
records for recovery; disappearance alone does not prove completion. Firestore
also stores user profiles.

Connection health lives separately under `driver_presence/{driverId}`. The
driver app publishes server-timestamped heartbeats and server disconnect hooks.
A scheduled reconciliation marks disconnected, unassigned available drivers
offline after grace without clearing active trips. The root transaction boundary
and remaining nontransactional lifecycle operations have scaling/concurrency
limits; see the [current driver guide](docs/current/driver.md).

## Where to put new code

Keep rendering, navigation reactions, and form interaction in widgets. Put
feature decisions and state transitions in the owning BLoC. Put API calls,
database access, and device interactions in repositories or services, then pass
those dependencies into the BLoC. Existing Google Places and Google Maps
widgets integrate directly with their SDKs at the presentation layer.

When planning or reviewing a change, check for similar code in both the Rider
and Driver apps. If both apps use the same behavior or data contract, suggest
moving the common code to the appropriate package under `packages/`. Use
`ulendo_core` for shared services and business logic, `ulendo_models` for data
types, and `ulendo_ui` for reusable widgets and styling. Keep each app's
feature-specific behavior in that app.
