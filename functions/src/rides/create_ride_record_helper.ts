import { RequestRideRequest, RideData, RideStatusEnum } from "../types/index";

export function createRideRecord(
  rideId: string, riderId: string, input: RequestRideRequest,
): RideData {
  return {
    rideId, riderId,
    pickup: {
      latitude: input.pickup.latitude,
      longitude: input.pickup.longitude,
      address: input.pickup.address,
    },
    dropoff: {
      latitude: input.dropoff.latitude,
      longitude: input.dropoff.longitude,
      address: input.dropoff.address,
    },
    status: RideStatusEnum.REQUESTED,
    createdAt: Date.now(),
  };
}
