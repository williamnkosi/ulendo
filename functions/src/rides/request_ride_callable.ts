import "../config/firebase";
import { getDatabase } from "firebase-admin/database";
import { https } from "firebase-functions/v1";
import { RequestRideResponse } from "../types/index";
import { requireUid, validateRideRequest } from "../shared/validation_helper";
import { createRideRecord } from "./create_ride_record_helper";
import { matchDriver } from "./matching_helper";

export const requestRideFunction = https.onCall(
  async (data: unknown, context): Promise<RequestRideResponse> => {
    const riderId = requireUid(context);
    validateRideRequest(data);
    const db = getDatabase();
    const pointer = await db.ref(`riderState/${riderId}/activeRideId`).get();
    if (pointer.exists()) {
      throw new https.HttpsError("failed-precondition", "Ride already active.");
    }
    const rideId = db.ref("active_rides").push().key;
    if (!rideId) throw new https.HttpsError("internal", "Cannot create ride.");
    const ride = createRideRecord(rideId, riderId, data);
    await db.ref().update({
      [`active_rides/${rideId}`]: ride,
      [`riderState/${riderId}/activeRideId`]: rideId,
    });
    const status = await matchDriver(ride);
    return { rideId, status };
  },
);
