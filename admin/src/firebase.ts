import { initializeApp } from 'firebase/app';
import { getFirestore } from 'firebase/firestore';

let _db: ReturnType<typeof getFirestore> | null = null;

export function getDb() {
  if (_db) return _db;

  const firebaseConfig = {
    apiKey: import.meta.env.VITE_FIREBASE_API_KEY,
    authDomain: import.meta.env.VITE_FIREBASE_AUTH_DOMAIN,
    projectId: import.meta.env.VITE_FIREBASE_PROJECT_ID,
    appId: import.meta.env.VITE_FIREBASE_APP_ID,
    messagingSenderId: import.meta.env.VITE_FIREBASE_MESSAGING_SENDER_ID,
    storageBucket: import.meta.env.VITE_FIREBASE_STORAGE_BUCKET,
  };

  const app = initializeApp(firebaseConfig);
  _db = getFirestore(app);
  return _db;
}
