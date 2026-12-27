import { Database, getDatabase } from "firebase-admin/database";
import { https, runWith } from "firebase-functions/v1";
import * as logger from "firebase-functions/logger";
import { CompletedRide, DriverStatusEnum, RideStatusEnum }
  from "../types/index";
import { RideState } from "./end_ride_helper";
import { hasLiveConnection } from "../drivers/connection_health_helper";
import { readTripHistory, saveTripHistory } from "./save_trip_history_helper";
import { notifyRiderRideEvent } from "./rider_notification_helper";

interface CompletionState extends RideState {
  ride_completions?: Record<string, CompletedRide>;
}

export const finishRideCompletionFunction = runWith({ failurePolicy: true })
  .database.ref("ride_completions/{rideId}").onCreate(async (snapshot) => {
    await finishCompletion(snapshot.val() as CompletedRide);
  });

export async function completeRide(
  uid: string, rideId: string, db: Database = getDatabase(),
) {
  let error: https.HttpsError | undefined;
  const stage = (current: CompletionState | null) => {
    error = undefined;
    if (!current) return current;
    const pending = current.ride_completions?.[rideId];
    const live = current.active_rides?.[rideId];
    if (pending) {
      if (pending.driverId === uid) return current;
      error = new https.HttpsError("permission-denied",
        "Assigned driver only.");
      return;
    }
    if (!live) return current;
    if (live.driverId !== uid) {
      error = new https.HttpsError("permission-denied",
        "Assigned driver only.");
      return;
    }
    if (live.status !== RideStatusEnum.IN_PROGRESS ||
      current.drivers?.[uid]?.activeRideId !== rideId ||
      current.riderState?.[live.riderId]?.activeRideId !== rideId ||
      !Number.isFinite(live.acceptedAt) || !Number.isFinite(live.arrivedAt) ||
      !Number.isFinite(live.startedAt)) {
      error = new https.HttpsError("failed-precondition",
        "Invalid ride state.");
      return;
    }
    const completed = { ...live, driverId: uid,
      status: RideStatusEnum.COMPLETED,
      completedAt: Date.now() } as CompletedRide;
    delete completed.driverLocation;
    return { ...current, ride_completions: {
      ...current.ride_completions, [rideId]: completed,
    } };
  };
  const staged = await db.ref().transaction(stage, undefined, false);
  if (error) throw error;
  const pending = (staged.snapshot.val() as CompletionState | null)
    ?.ride_completions?.[rideId];
  if (!staged.committed || !pending) {
    const saved = await readTripHistory(rideId);
    if (saved?.driverId !== uid || saved.rideId !== rideId ||
      saved.status !== RideStatusEnum.COMPLETED) {
      throw new https.HttpsError("not-found", "Ride not found.");
    }
  } else {
    await finishCompletion(pending, db);
  }
  return { rideId, status: RideStatusEnum.COMPLETED };
}

export async function finishCompletion(
  completed: CompletedRide, db: Database = getDatabase(),
): Promise<void> {
  await saveTripHistory(completed);
  const id = completed.rideId;
  let changed = false;
  let cleaned = false;
  const cleanup = (current: CompletionState | null) => {
    changed = false;
    cleaned = false;
    if (!current) return current;
    const pending = current.ride_completions?.[id];
    if (!pending) return current; // Another worker finished this operation.
    const live = current.active_rides?.[id];
    if (pending.driverId !== completed.driverId ||
      pending.riderId !== completed.riderId ||
      pending.completedAt !== completed.completedAt ||
      (live && (live.driverId !== completed.driverId ||
        live.riderId !== completed.riderId ||
        live.status !== RideStatusEnum.IN_PROGRESS ||
        live.startedAt !== completed.startedAt))) {
      changed = true;
      return;
    }
    const drivers = { ...current.drivers };
    const driver = drivers[completed.driverId];
    if (driver?.activeRideId === id) {
      const released = { ...driver };
      delete released.activeRideId;
      released.status = driver.status !== DriverStatusEnum.OFFLINE &&
        hasLiveConnection(current.driver_presence?.[completed.driverId],
          Date.now()) ? DriverStatusEnum.AVAILABLE : DriverStatusEnum.OFFLINE;
      drivers[completed.driverId] = released;
    }
    const riderState = { ...current.riderState };
    if (riderState[completed.riderId]?.activeRideId === id) {
      const rider = { ...riderState[completed.riderId] };
      delete rider.activeRideId;
      riderState[completed.riderId] = rider;
    }
    const activeRides = { ...current.active_rides };
    delete activeRides[id];
    const work = { ...current.ride_completions };
    delete work[id];
    cleaned = true;
    return { ...current, drivers, riderState,
      active_rides: activeRides, ride_completions: work };
  };
  const result = await db.ref().transaction(cleanup, undefined, false);
  if (!result.committed || changed) {
    throw new https.HttpsError("unavailable", "Completion needs recovery.");
  }
  if (cleaned) {
    await notifyRiderRideEvent(
      completed.riderId, completed, RideStatusEnum.COMPLETED,
    );
  }
}

export async function recoverCompletions(db: Database = getDatabase()) {
  const snapshot = await db.ref("ride_completions")
    .orderByChild("completedAt").limitToFirst(50).get();
  const work = Object.values(snapshot.val() || {}) as CompletedRide[];
  for (const completed of work) {
    try {
      await finishCompletion(completed, db);
    } catch (error) {
      logger.error("Completion recovery failed", {
        rideId: completed.rideId, error,
      });
    }
  }
}
