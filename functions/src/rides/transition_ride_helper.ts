import "../config/firebase";
import { getDatabase } from "firebase-admin/database";
import { https } from "firebase-functions/v1";
import {
  DriverStatusEnum,
  RideCommandResponse, RideStatusEnum,
} from "../types/index";
import { completeRide } from "./completion_helper";
import { releaseOffer, offerExpired, RideState } from "./end_ride_helper";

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
        return releaseOffer(current, ride, now);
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
  return completeRide(uid, rideId, db);
}
