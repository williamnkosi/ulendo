import { https } from "firebase-functions/v1";
import { RideStatusEnum } from "../types/index";
import { requireUid, validateRideCommand } from "../shared/validation_helper";
import { transitionRide } from "./transition_ride_helper";

export const completeRideFunction = https.onCall(
  async (data: unknown, context) => {
    const uid = requireUid(context);
    validateRideCommand(data);
    return transitionRide(
      uid, data.rideId, RideStatusEnum.IN_PROGRESS,
      RideStatusEnum.COMPLETED, "completedAt",
    );
  },
);
