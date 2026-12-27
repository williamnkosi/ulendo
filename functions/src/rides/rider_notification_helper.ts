import "../config/firebase";
import { DocumentSnapshot, Firestore, getFirestore }
  from "firebase-admin/firestore";
import { Messaging } from "firebase-admin/messaging";
import { RideData, RideStatusEnum } from "../types/ride";
import {
  DeviceNotificationPayload, notifyUserDevices, removeInvalidDevice,
} from "../shared/device_notification_helper";

export type RiderRideEventStatus =
  | RideStatusEnum.ACCEPTED
  | RideStatusEnum.ARRIVED
  | RideStatusEnum.IN_PROGRESS
  | RideStatusEnum.COMPLETED
  | RideStatusEnum.CANCELLED;

export type RiderNotificationRide = Pick<RideData, "rideId"> &
  Partial<Pick<RideData, "driverId" | "driverDetails" | "dropoff">>;

export function buildRiderRideNotification(
  ride: RiderNotificationRide,
  status: RiderRideEventStatus,
): DeviceNotificationPayload {
  const driverName = ride.driverDetails?.name?.trim();
  const dropoffAddress = ride.dropoff?.address?.trim();
  let title: string;
  let body: string;

  switch (status) {
  case RideStatusEnum.ACCEPTED:
    title = "Driver on the way";
    body = driverName ?
      `${driverName} is heading to your pickup.` :
      "Your driver is heading to your pickup.";
    break;
  case RideStatusEnum.ARRIVED:
    title = "Driver has arrived";
    body = driverName ?
      `${driverName} is waiting at your pickup location.` :
      "Your driver is waiting at your pickup location.";
    break;
  case RideStatusEnum.IN_PROGRESS:
    title = "Ride in progress";
    body = dropoffAddress ?
      `Heading to ${dropoffAddress}.` :
      "Your trip has started.";
    break;
  case RideStatusEnum.COMPLETED:
    title = "Ride completed";
    body = "Thanks for riding with Ulendo.";
    break;
  case RideStatusEnum.CANCELLED:
    title = "Ride cancelled";
    body = "Your ride has been cancelled.";
    break;
  }

  const data: Record<string, string> = {
    type: "ride_status",
    rideId: ride.rideId,
    status,
  };
  if (ride.driverId) {
    data.driverId = ride.driverId;
  }
  return { notification: { title, body }, data };
}

export async function removeInvalidRiderDevice(
  observed: DocumentSnapshot, db: Firestore = getFirestore(),
): Promise<void> {
  return removeInvalidDevice(observed, db);
}

export async function notifyRiderRideEvent(
  uid: string,
  ride: RiderNotificationRide,
  status: RiderRideEventStatus,
  firestore?: Firestore,
  sender?: Messaging,
): Promise<void> {
  return notifyUserDevices(
    "rider_devices",
    uid,
    buildRiderRideNotification(ride, status),
    "Rider",
    firestore,
    sender,
  );
}
