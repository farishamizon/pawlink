import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(new URL('../../functions/package.json', import.meta.url));
const { publicPetPhoto } = require('./qr-tag-lifecycle');

test('public portrait is restricted to the exact pet profile object with no access token', () => {
  const previous = process.env.FIREBASE_CONFIG;
  const bucket = 'demo-pawlink.firebasestorage.app';
  process.env.FIREBASE_CONFIG = JSON.stringify({ storageBucket: bucket });
  try {
    const before = 'https://firebasestorage.googleapis.com/v0/b/' + bucket + '/o/';
    const petId = 'synthetic-pet';
    const profile = before + 'pet_photos%2Fsynthetic-pet%2Fprofile.jpg';
    const publicUrl = url => publicPetPhoto({ photoUrl: url }, petId);
    assert.equal(publicUrl(profile + '?alt=media&token=private-value&v=42'), profile + '?alt=media&v=42');
    assert.equal(publicUrl(profile + '?v=bad'), profile + '?alt=media');
    assert.equal(publicUrl(before + 'diary_photos%2Fsynthetic-pet%2Fnote%2Fphoto.jpg'), null);
    assert.equal(publicUrl(profile.replace(petId, 'other-pet')), null);
    assert.equal(publicUrl(profile.replace(bucket, 'another-bucket')), null);
    assert.equal(publicUrl(profile.replace('firebasestorage.googleapis.com', 'example.invalid')), null);
    assert.equal(publicUrl(undefined), null);
  } finally {
    if (previous === undefined) delete process.env.FIREBASE_CONFIG;
    else process.env.FIREBASE_CONFIG = previous;
  }
});
