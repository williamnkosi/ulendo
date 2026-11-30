import "../config/firebase";
import { https } from "firebase-functions/v1";
import { RequestRideResponse, RideStatusEnum } from "../types/index";
import { requireUid, validateRideRequest } from "../shared/validation_helper";
import { reserveRide } from "./reserve_ride_helper";
import { matchDriver } from "./matching_helper";

export const requestRideFunction = https.onCall(
  async (data: unknown, context): Promise<RequestRideResponse> => {
    const riderId = requireUid(context);
    validateRideRequest(data);
    const ride = await reserveRide(riderId, data);
    // Acknowledge the initial request; clients watch its current phase by ID.
    const status = ride.status === RideStatusEnum.REQUESTED ?
      await matchDriver(ride) : RideStatusEnum.OFFERED;
    return { rideId: ride.rideId, status };
  },
);
