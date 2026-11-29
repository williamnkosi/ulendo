import { Message } from "firebase-admin/messaging";
import { Coordinates, DriverLocation } from "./location";

export enum DriverStatusEnum {
  OFFLINE = "offline",
  AVAILABLE = "available",
  OFFERED = "offered",
  BUSY = "busy",
}

/** Live record at drivers/{driverId}. RTDB omits cleared optional fields. */
export interface DriverState {
  status: DriverStatusEnum;
  location?: DriverLocation;
  geohash?: string;
  activeRideId?: string;
  fcmToken?: string;
  fcmTokenUpdatedAt?: number | string;
}

/** Located driver eligible for matching. */
export interface Driver extends Coordinates {
  driverId: string;
  geohash: string;
}

export type DriverNotification = Message;
