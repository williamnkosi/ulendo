import "../config/firebase";
import { https } from "firebase-functions/v1";
import { requireUid, validateRideCommand } from "../shared/validation_helper";
import { declineRide } from "./end_ride_helper";

export const declineRideFunction = https.onCall(async (data, context) => {
  const uid = requireUid(context);
  validateRideCommand(data);
  return declineRide(uid, data.rideId);
});
