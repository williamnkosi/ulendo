import { https } from "firebase-functions/v1";
import {
  RequestRideRequest, RideCommandRequest, RideLocation,
} from "../types/index";

export function requireUid(context: https.CallableContext): string {
  if (!context.auth) {
    throw new https.HttpsError("unauthenticated", "Sign in to continue.");
  }
  return context.auth.uid;
}

function isLocation(value: unknown): value is RideLocation {
  if (!value || typeof value !== "object") return false;
  const location = value as RideLocation;
  return typeof location.latitude === "number" &&
    Number.isFinite(location.latitude) &&
    Math.abs(location.latitude) <= 90 &&
    typeof location.longitude === "number" &&
    Number.isFinite(location.longitude) &&
    Math.abs(location.longitude) <= 180 &&
    typeof location.address === "string" &&
    location.address.trim().length > 0 && location.address.length <= 500;
}

export function validateRideRequest(
  data: unknown,
): asserts data is RequestRideRequest {
  const input = data as RequestRideRequest | null;
  if (!input || !isLocation(input.pickup) || !isLocation(input.dropoff)) {
    throw new https.HttpsError("invalid-argument", "Invalid ride locations.");
  }
}

export function validateRideCommand(
  data: unknown,
): asserts data is RideCommandRequest {
  const input = data as RideCommandRequest | null;
  if (!input || typeof input.rideId !== "string" ||
    !/^[a-zA-Z0-9_-]{1,128}$/.test(input.rideId)) {
    throw new https.HttpsError("invalid-argument", "Invalid ride ID.");
  }
}
