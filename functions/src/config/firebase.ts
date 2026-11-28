import { getApps, initializeApp } from "firebase-admin/app";

// Preserve environment/emulator configuration, with the existing dev fallback.
const app = getApps().find((candidate) => candidate.name === "[DEFAULT]");

if (!app) {
  initializeApp({
    databaseURL: process.env.FIREBASE_DATABASE_URL ||
      "https://ulendo-dev-default-rtdb.firebaseio.com",
  });
}
