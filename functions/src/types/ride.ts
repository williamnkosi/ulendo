import { DriverLocation, RideLocation } from "./location";
import { DriverDetails } from "./driver";

export enum RideStatusEnum {
  REQUESTED = "requested",
  OFFERED = "offered",
  ACCEPTED = "accepted",
  ARRIVED = "arrived",
  IN_PROGRESS = "in_progress",
  COMPLETED = "completed",
  CANCELLED = "cancelled",
  EXPIRED = "expired",
  DECLINED = "declined",
}

/** Live record at active_rides/{rideId}; timestamps are UTC Unix millis. */
export interface RideData {
  rideId: string;
  riderId: string;
  /** Absent until a driver is offered the ride. */
  driverId?: string;
  driverDetails?: DriverDetails;
  /** Latest live position published by the assigned driver. */
  driverLocation?: DriverLocation;
  status: RideStatusEnum;
  pickup: RideLocation;
  dropoff: RideLocation;
  createdAt: number;
  offerExpiresAt?: number;
  /** Drivers already offered this search; never offered twice. */
  attemptedDriverIds?: Record<string, boolean>;
  endedAt?: number;
  acceptedAt?: number;
  arrivedAt?: number;
  startedAt?: number;
  completedAt?: number;
}

/** Completed snapshot stored in Firestore rides/{rideId}. */
export interface CompletedRide extends RideData {
  status: RideStatusEnum.COMPLETED;
  driverId: string;
  acceptedAt: number;
  arrivedAt: number;
  startedAt: number;
  completedAt: number;
}
