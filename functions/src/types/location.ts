/** Coordinates in decimal degrees. */
export interface Coordinates {
  latitude: number;
  longitude: number;
}

export interface RideLocation extends Coordinates {
  address: string;
}

export interface DriverLocation extends Coordinates {
  /** UTC Unix timestamp in milliseconds. */
  updatedAt: number;
}
