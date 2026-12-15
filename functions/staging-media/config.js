"use strict";

const stage = "pawlink-staging-2026";
const production = "pawlink-29be6";
const region = "asia-southeast1";
const serviceName = "pawlink-media-decoder";
const productionAppIds = {
  web: "1:115297601519:web:285ed169072e704550581a",
  android: "1:115297601519:android:e1e2f9fb8ab0aaf850581a",
};

function mediaConfig(projectId, env = process.env) {
  const staging = projectId === stage;
  if (!staging && projectId !== production) throw new Error("Unsupported media project.");
  const firebaseProject = JSON.parse(env.FIREBASE_CONFIG || "{}").projectId;
  const runtimeProjects = [env.GCLOUD_PROJECT, env.GOOGLE_CLOUD_PROJECT, env.GCP_PROJECT, firebaseProject].filter(Boolean);
  if (!runtimeProjects.length || runtimeProjects.some(id => id !== projectId) ||
      env.FUNCTIONS_EMULATOR === "true" || env.FIRESTORE_EMULATOR_HOST ||
      env.STORAGE_EMULATOR_HOST || env.FIREBASE_STORAGE_EMULATOR_HOST ||
      env.FIREBASE_AUTH_EMULATOR_HOST) {
    throw new Error("Media runtime project does not match.");
  }

  const number = staging ? "546698792338" : "115297601519";
  const origin = "https://" + projectId + ".web.app";
  const runUrl = name => "https://" + name + "-" + number + "." + region + ".run.app";
  const rawBucket = projectId + "-evidence-raw";
  const approvedBucket = projectId + "-evidence-approved";
  const queueName = "projects/" + projectId + "/locations/" + region + "/queues/pawlink-media";
  const identity = name => name + "@" + projectId + ".iam.gserviceaccount.com";
  const appId = staging ? env.PAWLINK_STAGING_WEB_APP_ID : env.PAWLINK_MEDIA_WEB_APP_ID;
  const androidAppId = staging ? env.PAWLINK_STAGING_ANDROID_APP_ID : env.PAWLINK_MEDIA_ANDROID_APP_ID;
  const processorUrl = runUrl(staging ? "processstagingfoundpetmedia" : "processproductionfoundpetmedia");
  const decoderUrl = runUrl(serviceName);

  if (staging ? !/^1:546698792338:web:[a-f0-9]+$/.test(appId) ||
    (androidAppId !== undefined && !/^1:546698792338:android:[a-f0-9]+$/.test(androidAppId)) :
    env.PAWLINK_MEDIA_PROJECT !== production || appId !== productionAppIds.web ||
    androidAppId !== productionAppIds.android || env.PAWLINK_MEDIA_ORIGIN !== origin ||
    env.PAWLINK_MEDIA_RAW_BUCKET !== rawBucket || env.PAWLINK_MEDIA_APPROVED_BUCKET !== approvedBucket ||
    env.PAWLINK_MEDIA_QUEUE !== queueName || env.PAWLINK_MEDIA_PROCESSOR_URL !== processorUrl ||
    env.PAWLINK_MEDIA_DECODER_URL !== decoderUrl) {
    throw new Error("Invalid media environment configuration.");
  }

  const namespace = staging ? "stagedFoundMedia" : "productionFoundMedia";
  return Object.freeze({
    staging, projectId, origin, appId, androidAppId, rawBucket, approvedBucket, processorUrl,
    decoderUrl, queueName, queueCaller: identity("pawlink-media-task-caller"),
    signer: identity("pawlink-upload-signer"), reservation: identity("pawlink-media-reservation"),
    processor: identity("pawlink-media-processor"), reader: identity("pawlink-media-reader"),
    sweeper: identity("pawlink-media-sweeper"), sweepCaller: identity("pawlink-media-scheduler"),
    drafts: namespace + "Drafts", control: namespace + "Control/settings",
    quotas: namespace + "Quotas", bindings: namespace + "Bindings",
  });
}

module.exports = { mediaConfig, stage, production, region, serviceName };
