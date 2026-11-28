import "../config/firebase";
import { getDatabase } from "firebase-admin/database";
import { getMessaging } from "firebase-admin/messaging";
import * as logger from "firebase-functions/logger";
import { distanceBetween } from "geofire-common";
import {
  DriverState, DriverStatusEnum, RideData, RideStatusEnum,
} from "../types/index";

// Choose the closest available, unassigned driver for the happy path.
export async function matchDriver(
  ride: RideData,
): Promise<RideStatusEnum.REQUESTED | RideStatusEnum.OFFERED> {
  const db = getDatabase();
  const snapshot = await db.ref("drivers")
    .orderByChild("status").equalTo(DriverStatusEnum.AVAILABLE).get();
  const drivers = (snapshot.val() || {}) as Record<string, DriverState>;
  let selected: { id: string; state: DriverState } | undefined;
  let nearest = Infinity;
  for (const [id, state] of Object.entries(drivers)) {
    const location = state.location;
    if (id === ride.riderId || state.activeRideId || !location ||
      !Number.isFinite(location.latitude) ||
      !Number.isFinite(location.longitude) ||
      Math.abs(location.latitude) > 90 ||
      Math.abs(location.longitude) > 180) continue;
    const distance = distanceBetween(
      [ride.pickup.latitude, ride.pickup.longitude],
      [location.latitude, location.longitude],
    );
    if (distance < nearest) {
      nearest = distance;
      selected = { id, state };
    }
  }
  if (!selected) return RideStatusEnum.REQUESTED;
  await db.ref().update({
    [`active_rides/${ride.rideId}/driverId`]: selected.id,
    [`active_rides/${ride.rideId}/status`]: RideStatusEnum.OFFERED,
    [`drivers/${selected.id}/status`]: DriverStatusEnum.OFFERED,
    [`drivers/${selected.id}/activeRideId`]: ride.rideId,
  });
  if (selected.state.fcmToken) {
    try {
      await getMessaging().send({
        token: selected.state.fcmToken,
        notification: { title: "New ride request", body: ride.pickup.address },
        data: { rideId: ride.rideId },
      });
    } catch (error) {
      logger.warn("Ride offered; notification failed", {
        rideId: ride.rideId, error,
      });
    }
  }
  return RideStatusEnum.OFFERED;
}
