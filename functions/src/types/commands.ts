import { RideLocation } from "./location";
import { RideStatusEnum } from "./ride";

/** The authenticated caller supplies identity, never the request body. */
export interface RequestRideRequest {
  pickup: RideLocation;
  dropoff: RideLocation;
}

export interface RequestRideResponse {
  rideId: string;
  status: RideStatusEnum.REQUESTED | RideStatusEnum.OFFERED;
}

/** Input shared by accept, arrive, start, and complete commands. */
export interface RideCommandRequest {
  rideId: string;
}

export interface RideCommandResponse {
  rideId: string;
  status: RideStatusEnum;
}
