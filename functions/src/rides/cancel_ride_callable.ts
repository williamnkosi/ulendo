import "../config/firebase";
import { https } from "firebase-functions/v1";
import { requireUid, validateRideCommand } from "../shared/validation_helper";
import { cancelRide } from "./end_ride_helper";

export const cancelRideFunction = https.onCall(async (data, context) => {
  const uid = requireUid(context);
  validateRideCommand(data);
  return cancelRide(uid, data.rideId);
});
