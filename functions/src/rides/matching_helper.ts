import "../config/firebase";
import { Database, getDatabase } from "firebase-admin/database";
import { getMessaging } from "firebase-admin/messaging";
import * as logger from "firebase-functions/logger";
import { distanceBetween } from "geofire-common";
import {
  DriverState, DriverStatusEnum, RideData, RideStatusEnum, driverDetails,
} from "../types/index";
import {
  DriverPresence, hasLiveConnection, isRecent, LOCATION_MAX_AGE_MS,
} from "../drivers/connection_health_helper";
import { MAX_OFFERS, OFFER_DURATION_MS, searchExpired }
  from "./end_ride_helper";

export const MAX_PICKUP_DISTANCE_KM = 5;

interface MatchingState {
  driver_approvals?: Record<string, boolean>;
  drivers?: Record<string, DriverState>;
  active_rides?: Record<string, RideData>;
  driver_presence?: Record<string, DriverPresence>;
  riderState?: Record<string, { activeRideId?: string }>;
}

// Candidate discovery is advisory. Eligibility and both sides of assignment
// are committed together so offline commands and competing matches cannot win.
export async function matchDriver(
  ride: RideData,
  db: Database = getDatabase(),
): Promise<RideStatusEnum.REQUESTED | RideStatusEnum.OFFERED> {
  const snapshot = await db.ref("drivers")
    .orderByChild("status").equalTo(DriverStatusEnum.AVAILABLE).get();
  const candidates = Object.keys(snapshot.val() || {}).sort();
  if (candidates.length === 0) return RideStatusEnum.REQUESTED;
  let selectedId: string | undefined;
  const result = await db.ref().transaction((current: MatchingState | null) => {
    selectedId = undefined; // The SDK may rerun this callback after a conflict.
    // Return unchanged data, including an initial uncached null, to compare
    // against server state before deciding that the ride/driver is missing.
    if (!current) return current;
    const live = current.active_rides?.[ride.rideId];
    if (!live || live.riderId !== ride.riderId || live.driverId ||
      current.riderState?.[live.riderId]?.activeRideId !== live.rideId ||
      live.status !== RideStatusEnum.REQUESTED) return current;
    let nearest = Infinity;
    const now = Date.now();
    if (searchExpired(live, now) ||
      Object.keys(live.attemptedDriverIds || {}).length >= MAX_OFFERS) {
      return current;
    }
    for (const id of candidates) {
      const state = current.drivers?.[id];
      const location = state?.location;
      if (current.driver_approvals?.[id] !== true ||
        live.attemptedDriverIds?.[id] ||
        !state || state.status !== DriverStatusEnum.AVAILABLE ||
        !driverDetails(id, state.identification) ||
        id === live.riderId || state.activeRideId || !location ||
        !hasLiveConnection(current.driver_presence?.[id], now) ||
        !isRecent(location.updatedAt, now, LOCATION_MAX_AGE_MS) ||
        !Number.isFinite(location.latitude) ||
        !Number.isFinite(location.longitude) ||
        Math.abs(location.latitude) > 90 ||
        Math.abs(location.longitude) > 180) continue;
      const distance = distanceBetween(
        [live.pickup.latitude, live.pickup.longitude],
        [location.latitude, location.longitude],
      );
      if (distance <= MAX_PICKUP_DISTANCE_KM && distance < nearest) {
        nearest = distance;
        selectedId = id;
      }
    }
    if (!selectedId) return current;
    return {
      ...current,
      drivers: {
        ...current.drivers,
        [selectedId]: {
          ...current.drivers?.[selectedId],
          status: DriverStatusEnum.OFFERED, activeRideId: ride.rideId,
        },
      },
      active_rides: {
        ...current.active_rides,
        [ride.rideId]: {
          ...live, driverId: selectedId, status: RideStatusEnum.OFFERED,
          driverDetails: driverDetails(selectedId,
            current.drivers?.[selectedId]?.identification),
          offerExpiresAt: now + OFFER_DURATION_MS,
          attemptedDriverIds: {
            ...live.attemptedDriverIds, [selectedId]: true,
          },
        },
      },
    };
  }, undefined, false);
  const committed = result.snapshot.val() as MatchingState | null;
  const offered = committed?.active_rides?.[ride.rideId];
  if (!result.committed || offered?.status !== RideStatusEnum.OFFERED ||
    !offered.driverId ||
    committed?.drivers?.[offered.driverId]?.activeRideId !== ride.rideId) {
    return RideStatusEnum.REQUESTED;
  }
  // Only the callback that actually assigned this ride sends a notification.
  // FCM is outside the transaction and cannot roll back a committed offer.
  const token = selectedId && committed?.drivers?.[selectedId]?.fcmToken;
  if (token) {
    try {
      await getMessaging().send({
        token,
        notification: { title: "New ride request", body: ride.pickup.address },
        data: { rideId: ride.rideId },
      });
    } catch (error) {
      const code = (error as { code?: string }).code;
      if (code === "messaging/registration-token-not-registered" ||
        code === "messaging/invalid-registration-token") {
        await db.ref(`drivers/${selectedId}`).transaction(
          (driver: DriverState | null) => {
            if (!driver || driver.fcmToken !== token) return driver;
            const cleaned = { ...driver };
            delete cleaned.fcmToken;
            delete cleaned.fcmTokenUpdatedAt;
            return cleaned;
          }, undefined, false,
        ).catch((cleanupError) => {
          logger.warn("Invalid notification token cleanup failed",
            cleanupError);
        });
      }
      logger.warn("Ride offered; notification failed", {
        rideId: ride.rideId, error,
      });
    }
  }
  return RideStatusEnum.OFFERED;
}
