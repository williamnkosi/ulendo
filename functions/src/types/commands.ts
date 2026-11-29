import { RideLocation } from "./location";
import { RideStatusEnum } from "./ride";
import { DriverStatusEnum } from "./driver";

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

/** Availability commands take no data; identity comes from authentication. */
export interface DriverAvailabilityResponse {
  driverId: string;
  status: DriverStatusEnum.AVAILABLE | DriverStatusEnum.OFFLINE;
}
