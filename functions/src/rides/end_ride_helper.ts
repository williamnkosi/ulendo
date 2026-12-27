import { Database, getDatabase } from "firebase-admin/database";
import { https } from "firebase-functions/v1";
import { DriverState, DriverStatusEnum, RideData, RideStatusEnum }
  from "../types/index";
import { DriverPresence, hasLiveConnection }
  from "../drivers/connection_health_helper";
import { notifyRiderRideEvent } from "./rider_notification_helper";

export const OFFER_DURATION_MS = 20_000;
export const SEARCH_DURATION_MS = 120_000;
export const MAX_OFFERS = 3;

export function searchExpired(ride: RideData, now: number): boolean {
  return !Number.isFinite(ride.createdAt) ||
    ride.createdAt + SEARCH_DURATION_MS <= now;
}
export interface RideState {
  active_rides?: Record<string, RideData>;
  drivers?: Record<string, DriverState>;
  riderState?: Record<string, { activeRideId?: string }>;
  driver_presence?: Record<string, DriverPresence>;
}

export function offerExpired(ride: RideData, now: number): boolean {
  const deadline = ride.offerExpiresAt ?? ride.createdAt + OFFER_DURATION_MS;
  return !Number.isFinite(deadline) || deadline <= now;
}

// One commit records the outcome and releases only matching participant slots.
export function endRide(
  current: RideState, ride: RideData,
  status: RideStatusEnum.CANCELLED | RideStatusEnum.EXPIRED |
    RideStatusEnum.DECLINED, now: number,
): RideState {
  const ended = { ...ride, status, endedAt: now };
  delete ended.driverLocation;
  const drivers = { ...current.drivers };
  if (ride.driverId && drivers[ride.driverId]?.activeRideId === ride.rideId) {
    const driver = { ...drivers[ride.driverId] };
    delete driver.activeRideId;
    driver.status = driver.status !== DriverStatusEnum.OFFLINE &&
      hasLiveConnection(current.driver_presence?.[ride.driverId], now) ?
      DriverStatusEnum.AVAILABLE : DriverStatusEnum.OFFLINE;
    drivers[ride.driverId] = driver;
  }
  const riderState = { ...current.riderState };
  if (riderState[ride.riderId]?.activeRideId === ride.rideId) {
    const rider = { ...riderState[ride.riderId] };
    delete rider.activeRideId;
    riderState[ride.riderId] = rider;
  }
  return { ...current, drivers, riderState,
    active_rides: { ...current.active_rides, [ride.rideId]: ended } };
}

// Release an offer, keeping rider occupancy while searching.
export function releaseOffer(
  current: RideState, ride: RideData, now: number,
): RideState {
  const attempts = { ...ride.attemptedDriverIds };
  if (ride.driverId) attempts[ride.driverId] = true;
  const released = endRide(current, { ...ride, attemptedDriverIds: attempts },
    RideStatusEnum.EXPIRED, now);
  if (searchExpired(ride, now) || Object.keys(attempts).length >= MAX_OFFERS) {
    return released;
  }
  const requested = { ...ride, status: RideStatusEnum.REQUESTED,
    attemptedDriverIds: attempts };
  delete requested.driverId;
  delete requested.driverDetails;
  delete requested.driverLocation;
  delete requested.offerExpiresAt;
  delete requested.endedAt;
  return { ...released,
    active_rides: { ...released.active_rides, [ride.rideId]: requested },
    riderState: { ...released.riderState,
      [ride.riderId]: { ...current.riderState?.[ride.riderId] },
    },
  };
}

export async function cancelRide(
  uid: string, rideId: string, db: Database = getDatabase(),
) {
  let error: https.HttpsError | undefined;
  let cancelledAt: number | undefined;
  const result = await db.ref().transaction((current: RideState | null) => {
    error = undefined;
    cancelledAt = undefined;
    if (!current) return current;
    const ride = current.active_rides?.[rideId];
    if (!ride || ride.riderId !== uid) {
      error = new https.HttpsError("permission-denied", "Your ride only.");
      return;
    }
    if (ride.status === RideStatusEnum.CANCELLED ||
      ride.status === RideStatusEnum.EXPIRED) return current;
    if (![RideStatusEnum.REQUESTED, RideStatusEnum.OFFERED,
      RideStatusEnum.ACCEPTED, RideStatusEnum.ARRIVED].includes(ride.status)) {
      error = new https.HttpsError("failed-precondition",
        "Cancellation is only available before the ride starts.");
      return;
    }
    const now = Date.now();
    cancelledAt = now;
    return endRide(current, ride, RideStatusEnum.CANCELLED, now);
  }, undefined, false);
  if (error) throw error;
  const ride = (result.snapshot.val() as RideState | null)
    ?.active_rides?.[rideId];
  if (!result.committed || !ride ||
    ![RideStatusEnum.CANCELLED, RideStatusEnum.EXPIRED].includes(ride.status)) {
    throw new https.HttpsError("failed-precondition", "Ride is unavailable.");
  }
  if (cancelledAt !== undefined && ride.status === RideStatusEnum.CANCELLED &&
    ride.endedAt === cancelledAt) {
    await notifyRiderRideEvent(ride.riderId, ride, RideStatusEnum.CANCELLED);
  }
  return { rideId, status: ride.status };
}

export async function expireRideOffers(db: Database = getDatabase()) {
  const candidates = Object.keys((await db.ref("active_rides")
    .orderByChild("status").equalTo(RideStatusEnum.OFFERED).get()).val() || {});
  const requestedSnapshot = await db.ref("active_rides")
    .orderByChild("status").equalTo(RideStatusEnum.REQUESTED).get();
  const requested = Object.keys(requestedSnapshot.val() || {});
  const offered = await db.ref("drivers").orderByChild("status")
    .equalTo(DriverStatusEnum.OFFERED).get();
  const offeredDrivers = Object.keys(offered.val() || {});
  if (!candidates.length && !requested.length && !offeredDrivers.length) return;
  await db.ref().transaction((current: RideState | null) => {
    if (!current) return current;
    let next = current;
    const now = Date.now();
    for (const id of requested) {
      const ride = next.active_rides?.[id];
      // Matching and cancellation share this transaction boundary.
      if (ride?.status === RideStatusEnum.REQUESTED &&
        searchExpired(ride, now)) {
        next = endRide(next, ride, RideStatusEnum.EXPIRED, now);
      }
    }
    for (const id of candidates) {
      const ride = next.active_rides?.[id];
      if (ride?.status === RideStatusEnum.OFFERED && offerExpired(ride, now)) {
        next = releaseOffer(next, ride, now);
      }
    }
    for (const id of offeredDrivers) {
      const driver = next.drivers?.[id];
      if (driver?.status !== DriverStatusEnum.OFFERED) continue;
      const ride = driver.activeRideId ?
        next.active_rides?.[driver.activeRideId] : undefined;
      if (ride && ride.driverId === id &&
        [RideStatusEnum.CANCELLED, RideStatusEnum.EXPIRED,
          RideStatusEnum.DECLINED].includes(ride.status)) {
        next = endRide(next, ride,
          ride.status as RideStatusEnum.CANCELLED |
          RideStatusEnum.EXPIRED | RideStatusEnum.DECLINED,
          ride.endedAt ?? now);
      } else if (!ride || ride.driverId !== id) {
        // An orphaned offer is not proof of a usable assignment. Clear the
        // stale slot and require an explicit online action to resume matching.
        const cleaned = { ...driver, status: DriverStatusEnum.OFFLINE };
        delete cleaned.activeRideId;
        next = { ...next, drivers: { ...next.drivers, [id]: cleaned } };
      }
    }
    return next;
  }, undefined, false);
}

export async function declineRide(
  uid: string, rideId: string, db: Database = getDatabase(),
) {
  let error: https.HttpsError | undefined;
  const result = await db.ref().transaction((current: RideState | null) => {
    error = undefined;
    if (!current) return current;
    const ride = current.active_rides?.[rideId];
    if (ride?.attemptedDriverIds?.[uid] && (ride.driverId !== uid ||
      [RideStatusEnum.EXPIRED, RideStatusEnum.CANCELLED,
        RideStatusEnum.DECLINED].includes(ride.status))) {
      return current; // An old decline must not change a newer assignment.
    }
    if (!ride || ride.driverId !== uid) {
      error = new https.HttpsError("permission-denied",
        "Assigned driver only.");
      return;
    }
    if (ride.status === RideStatusEnum.DECLINED) return current;
    if (ride.status !== RideStatusEnum.OFFERED ||
      current.drivers?.[uid]?.activeRideId !== rideId) {
      error = new https.HttpsError("failed-precondition", "Offer unavailable.");
      return;
    }
    return releaseOffer(current, ride, Date.now());
  }, undefined, false);
  if (error) throw error;
  if (!result.committed ||
    !(result.snapshot.val() as RideState | null)
      ?.active_rides?.[rideId]?.attemptedDriverIds?.[uid]) {
    throw new https.HttpsError("failed-precondition", "Offer unavailable.");
  }
  return { rideId, status: RideStatusEnum.DECLINED };
}
