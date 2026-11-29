import { Database, getDatabase } from "firebase-admin/database";
import { https } from "firebase-functions/v1";
import { DriverState, DriverStatusEnum, RideData, RideStatusEnum }
  from "../types/index";
import { DriverPresence, hasLiveConnection }
  from "../drivers/connection_health_helper";

export const OFFER_DURATION_MS = 20_000;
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
  status: RideStatusEnum.CANCELLED | RideStatusEnum.EXPIRED, now: number,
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

export async function cancelRide(
  uid: string, rideId: string, db: Database = getDatabase(),
) {
  let error: https.HttpsError | undefined;
  const result = await db.ref().transaction((current: RideState | null) => {
    error = undefined;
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
    return endRide(current, ride, RideStatusEnum.CANCELLED, Date.now());
  }, undefined, false);
  if (error) throw error;
  const ride = (result.snapshot.val() as RideState | null)
    ?.active_rides?.[rideId];
  if (!result.committed || !ride ||
    ![RideStatusEnum.CANCELLED, RideStatusEnum.EXPIRED].includes(ride.status)) {
    throw new https.HttpsError("failed-precondition", "Ride is unavailable.");
  }
  return { rideId, status: ride.status };
}

export async function expireRideOffers(db: Database = getDatabase()) {
  const candidates = Object.keys((await db.ref("active_rides")
    .orderByChild("status").equalTo(RideStatusEnum.OFFERED).get()).val() || {});
  if (!candidates.length) return;
  await db.ref().transaction((current: RideState | null) => {
    if (!current) return current;
    let next = current;
    const now = Date.now();
    for (const id of candidates) {
      const ride = next.active_rides?.[id];
      if (ride?.status === RideStatusEnum.OFFERED && offerExpired(ride, now)) {
        next = endRide(next, ride, RideStatusEnum.EXPIRED, now);
      }
    }
    return next;
  }, undefined, false);
}
