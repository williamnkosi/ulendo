import "../config/firebase";
import { getDatabase } from "firebase-admin/database";
import { https } from "firebase-functions/v1";
import {
  CompletedRide, DriverStatusEnum, RideData,
  RideCommandResponse, RideStatusEnum,
} from "../types/index";
import { readTripHistory, saveTripHistory } from "./save_trip_history_helper";
import { endRide, offerExpired, RideState } from "./end_ride_helper";
import { hasLiveConnection } from "../drivers/connection_health_helper";

const phases = [RideStatusEnum.OFFERED, RideStatusEnum.ACCEPTED,
  RideStatusEnum.ARRIVED, RideStatusEnum.IN_PROGRESS];

export async function transitionRide(
  uid: string, rideId: string,
  expected: RideStatusEnum, next: RideStatusEnum,
  timestamp: "acceptedAt" | "arrivedAt" | "startedAt" | "completedAt",
): Promise<RideCommandResponse> {
  const db = getDatabase();
  if (next !== RideStatusEnum.COMPLETED) {
    let error: https.HttpsError | undefined;
    let expired = false;
    const result = await db.ref().transaction((current: RideState | null) => {
      error = undefined;
      expired = false;
      if (!current) return current;
      const ride = current.active_rides?.[rideId];
      if (!ride || ride.driverId !== uid) {
        error = new https.HttpsError("permission-denied",
          "Assigned driver only.");
        return;
      }
      // A lost acknowledgement may be retried after another phase advanced.
      // Acknowledge the original command without changing phase or timestamps.
      if (phases.indexOf(ride.status) >= phases.indexOf(next) &&
        phases.includes(next) && Number.isFinite(ride[timestamp])) {
        return current;
      }
      if (ride.status !== expected ||
        current.drivers?.[uid]?.activeRideId !== rideId) {
        error = new https.HttpsError("failed-precondition",
          "Invalid ride status.");
        return;
      }
      const now = Date.now();
      if (expected === RideStatusEnum.OFFERED && offerExpired(ride, now)) {
        expired = true;
        return endRide(current, ride, RideStatusEnum.EXPIRED, now);
      }
      return { ...current,
        active_rides: { ...current.active_rides,
          [rideId]: { ...ride, status: next, [timestamp]: now } },
        drivers: { ...current.drivers, [uid]: { ...current.drivers?.[uid],
          status: DriverStatusEnum.BUSY } },
      };
    }, undefined, false);
    if (error) throw error;
    const confirmed = (result.snapshot.val() as RideState | null)
      ?.active_rides?.[rideId];
    if (!result.committed || expired || !confirmed ||
      phases.indexOf(confirmed.status) < phases.indexOf(next) ||
      !Number.isFinite(confirmed[timestamp])) {
      throw new https.HttpsError("failed-precondition", expired ?
        "This offer has expired." : "Ride is unavailable.");
    }
    return { rideId, status: next };
  }
  const snapshot = await db.ref(`active_rides/${rideId}`).get();
  if (!snapshot.exists()) {
    const saved = await readTripHistory(rideId);
    if (saved?.driverId === uid && saved.rideId === rideId &&
      saved.status === RideStatusEnum.COMPLETED) {
      return { rideId, status: next };
    }
    throw new https.HttpsError("not-found", "Ride not found.");
  }
  const ride = snapshot.val() as RideData;
  if (ride.driverId !== uid) {
    throw new https.HttpsError("permission-denied", "Assigned driver only.");
  }
  if (ride.status !== expected) {
    throw new https.HttpsError("failed-precondition", "Invalid ride status.");
  }
  const now = Date.now();
  if (ride.acceptedAt === undefined || ride.arrivedAt === undefined ||
    ride.startedAt === undefined) {
    throw new https.HttpsError("failed-precondition", "Missing trip times.");
  }
  const completed: CompletedRide = {
    ...ride, driverId: uid, status: RideStatusEnum.COMPLETED,
    acceptedAt: ride.acceptedAt, arrivedAt: ride.arrivedAt,
    startedAt: ride.startedAt, completedAt: now,
  };
  await saveTripHistory(completed);
  // Saving history may succeed even if this cleanup's response is lost.
  // Retrying must never clear a newer ride or change its driver's availability.
  let error: https.HttpsError | undefined;
  const result = await db.ref().transaction((current: RideState | null) => {
    error = undefined;
    if (!current) return current;
    const live = current.active_rides?.[rideId];
    if (!live) return current;
    if (live.driverId !== uid || live.riderId !== ride.riderId ||
      live.status !== expected || live.startedAt !== ride.startedAt) {
      error = new https.HttpsError("failed-precondition", "Ride changed.");
      return;
    }
    const activeRides = { ...current.active_rides };
    delete activeRides[rideId];
    const drivers = { ...current.drivers };
    if (drivers[uid]?.activeRideId === rideId) {
      const driver = { ...drivers[uid] };
      delete driver.activeRideId;
      driver.status = driver.status !== DriverStatusEnum.OFFLINE &&
        hasLiveConnection(current.driver_presence?.[uid], Date.now()) ?
        DriverStatusEnum.AVAILABLE : DriverStatusEnum.OFFLINE;
      drivers[uid] = driver;
    }
    const riderState = { ...current.riderState };
    if (riderState[ride.riderId]?.activeRideId === rideId) {
      const rider = { ...riderState[ride.riderId] };
      delete rider.activeRideId;
      riderState[ride.riderId] = rider;
    }
    return { ...current, active_rides: activeRides, drivers, riderState };
  }, undefined, false);
  if (error) throw error;
  if (!result.committed) {
    throw new https.HttpsError("unavailable", "Retry completing the ride.");
  }
  return { rideId, status: next };
}
