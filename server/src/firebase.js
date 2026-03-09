import admin from 'firebase-admin';

let db;

if (process.env.ALERTO_MOCK_DB === 'true' || !process.env.FIREBASE_PROJECT_ID) {
  console.warn('⚠️  ALERTO_MOCK_DB is true or credentials missing. Using MOCK database.');
  db = {
    collection: (name) => ({
      add: async (doc) => {
        console.log(`[MOCK DB] Added to ${name}:`, JSON.stringify(doc, null, 2));
        return { id: 'mock-' + Date.now() };
      }
    })
  };
} else {
  const app = admin.initializeApp({
    credential: admin.credential.cert({
      projectId: process.env.FIREBASE_PROJECT_ID,
      clientEmail: process.env.FIREBASE_CLIENT_EMAIL,
      privateKey: process.env.FIREBASE_PRIVATE_KEY?.replace(/\\n/g, '\n'),
    }),
  });
  db = admin.firestore(app);
}

export { db };
