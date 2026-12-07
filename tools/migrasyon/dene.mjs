// Emülatörde sahte veriyle dry-run ve --apply. Üretim yok.
import { spawnSync } from 'node:child_process';
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

if (!process.env.FIRESTORE_EMULATOR_HOST) {
  console.error('FIRESTORE_EMULATOR_HOST gerekli');
  process.exit(1);
}

initializeApp({ projectId: process.env.GCLOUD_PROJECT || 'demo-myvibel-rules' });
const db = getFirestore();

await db.collection('usernames').doc('denemead').set({
  uid: 'uid-deneme',
  kullaniciAdi: 'denemead',
  email: 'gizli@example.com',
});
await db.collection('usernames').doc('temizad').set({
  uid: 'uid-temiz',
  kullaniciAdi: 'temizad',
});
await db
  .collection('users')
  .doc('uid-deneme')
  .collection('private')
  .doc('loginEmail')
  .set({ email: 'gizli@example.com' });
await db
  .collection('users')
  .doc('uid-deneme')
  .collection('private')
  .doc('account')
  .set({ email: 'gizli@example.com' });

function betik(args) {
  const sonuc = spawnSync(process.execPath, ['eposta-temizle.mjs', ...args], {
    stdio: 'inherit',
    env: process.env,
  });
  if (sonuc.status !== 0) {
    throw new Error(`eposta-temizle ${args.join(' ')} kod ${sonuc.status}`);
  }
}

betik([]);
const kuruUsername = await db.collection('usernames').doc('denemead').get();
const kuruLogin = await db
  .collection('users')
  .doc('uid-deneme')
  .collection('private')
  .doc('loginEmail')
  .get();
if (kuruUsername.get('email') !== 'gizli@example.com' || !kuruLogin.exists) {
  throw new Error('dry-run yazdı');
}

betik(['--apply']);
const sonraUsername = await db.collection('usernames').doc('denemead').get();
const sonraTemiz = await db.collection('usernames').doc('temizad').get();
const sonraLogin = await db
  .collection('users')
  .doc('uid-deneme')
  .collection('private')
  .doc('loginEmail')
  .get();
const hesap = await db
  .collection('users')
  .doc('uid-deneme')
  .collection('private')
  .doc('account')
  .get();

if (sonraUsername.get('email') != null) throw new Error('email alanı kaldı');
if (sonraUsername.get('uid') !== 'uid-deneme') throw new Error('uid silindi');
if (!sonraTemiz.exists || sonraTemiz.get('uid') !== 'uid-temiz') {
  throw new Error('emailsiz belge bozuldu');
}
if (sonraLogin.exists) throw new Error('loginEmail kaldı');
if (!hesap.exists || hesap.get('email') !== 'gizli@example.com') {
  throw new Error('account belgesi bozuldu');
}
console.log('emülatör göç denemesi tamam');
