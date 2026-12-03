import "../config/firebase";
import { Firestore, getFirestore } from "firebase-admin/firestore";
import { https } from "firebase-functions/v1";
import { requireUid } from "../shared/validation_helper";
import {
  deviceFields, deviceId, registerDevice, unregisterDevice,
} from "../shared/device_registration_helper";

export const driverDeviceFields = deviceFields;
export const driverDeviceId = deviceId;
export function registerDriverDevice(
  uid: string, input: unknown, db: Firestore = getFirestore(),
) {
  return registerDevice("driver_devices", uid, input, db);
}
export function unregisterDriverDevice(
  uid: string, input: unknown, db: Firestore = getFirestore(),
) {
  return unregisterDevice("driver_devices", uid, input, db);
}
export const registerDriverDeviceFunction = https.onCall((data, context) =>
  registerDriverDevice(requireUid(context), data));
export const unregisterDriverDeviceFunction = https.onCall((data, context) =>
  unregisterDriverDevice(requireUid(context), data));
