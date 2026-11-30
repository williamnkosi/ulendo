import { Database, getDatabase } from "firebase-admin/database";
import { https } from "firebase-functions/v1";
import { RequestRideRequest, RideData, RideStatusEnum } from "../types/index";
import { createRideRecord } from "./create_ride_record_helper";
import { RideState } from "./end_ride_helper";

export async function reserveRide(
  riderId: string, input: RequestRideRequest, db: Database = getDatabase(),
): Promise<RideData> {
  const id = db.ref("active_rides").push().key;
  if (!id) throw new https.HttpsError("internal", "Cannot create ride.");
  const proposed = createRideRecord(id, riderId, input);
  let selected = id;
  let error: https.HttpsError | undefined;
  const result = await db.ref().transaction((value: RideState | null) => {
    error = undefined;
    selected = id;
    const current = value ?? {};
    const activeId = current.riderState?.[riderId]?.activeRideId;
    if (activeId) {
      const existing = current.active_rides?.[activeId];
      if (!existing || existing.riderId !== riderId) {
        error = new https.HttpsError("failed-precondition",
          "Active ride needs recovery. Contact support.");
        return;
      }
      if (![RideStatusEnum.CANCELLED, RideStatusEnum.EXPIRED,
        RideStatusEnum.DECLINED, RideStatusEnum.COMPLETED]
        .includes(existing.status)) {
        const same = (a: typeof input.pickup, b: typeof input.pickup) =>
          a.latitude === b.latitude && a.longitude === b.longitude &&
          a.address === b.address;
        if (!same(existing.pickup, input.pickup) ||
          !same(existing.dropoff, input.dropoff)) {
          error = new https.HttpsError("failed-precondition",
            "A different ride is already active.");
          return;
        }
        selected = activeId;
        return current;
      }
    }
    return { ...current,
      active_rides: { ...current.active_rides, [id]: proposed },
      riderState: { ...current.riderState,
        [riderId]: { ...current.riderState?.[riderId], activeRideId: id } },
    };
  }, undefined, false);
  if (error) throw error;
  const ride = (result.snapshot.val() as RideState | null)
    ?.active_rides?.[selected];
  if (!result.committed || !ride) {
    throw new https.HttpsError("unavailable", "Retry requesting your ride.");
  }
  return ride;
}
