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
  identification?: Record<string, unknown>;
  status: DriverStatusEnum;
  location?: DriverLocation;
  geohash?: string;
  activeRideId?: string;
  fcmToken?: string;
  fcmTokenUpdatedAt?: number | string;
}

export interface DriverDetails {
  driverId: string;
  name: string;
  vehicleMake: string;
  vehicleModel: string;
  vehicleColor: string;
  plate: string;
}

// Allowlisted, driver-supplied public identification; not verification.
export function driverDetails(
  driverId: string, value: unknown,
): DriverDetails | undefined {
  if (!value || typeof value !== "object" || Array.isArray(value)) return;
  const record = value as Record<string, unknown>;
  const fields: Record<string, string> = {};
  for (const [key, limit] of Object.entries({
    name: 100, vehicleMake: 50, vehicleModel: 50, vehicleColor: 50, plate: 20,
  })) {
    const text = record[key];
    if (typeof text !== "string" || !text.trim() ||
      text.trim().length > limit) return;
    fields[key] = text.trim();
  }
  return { driverId, name: fields.name, vehicleMake: fields.vehicleMake,
    vehicleModel: fields.vehicleModel, vehicleColor: fields.vehicleColor,
    plate: fields.plate };
}

/** Located driver eligible for matching. */
export interface Driver extends Coordinates {
  driverId: string;
  geohash: string;
}

export type DriverNotification = Message;
