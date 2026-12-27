/**
 * MedPulse Website Configuration
 * Edit values here anytime without touching layout or styles.
 */
window.MEDPULSE_CONFIG = {
  appName: "MedPulse",
  tagline: "Every dose, on time. Peace of mind for every family.",
  subheadline:
    "A calm, private medication companion built for real life — scan your medicine strip, receive reliable reminders, keep loved ones informed with your consent, and bring clear health records to every doctor visit.",
  version: "v1.0.0",
  // Direct APK download URL (also refreshed automatically from latest release)
  directApkUrl:
    "https://github.com/PriyanshuBal/medication-reminder-app/releases/download/v1.0.0/app-release.apk",
  latestReleaseApi:
    "https://api.github.com/repos/PriyanshuBal/medication-reminder-app/releases/latest",
  apkFileName: "MedPulse-v1.0.0.apk",
  // Privacy-safe download click hook (never sends personal or health data)
  onTrackDownloadClick(partnerCode) {
    if (typeof window.gtag === "function") {
      window.gtag("event", "apk_download_click", { partner_code: partnerCode });
    }
    console.info("medpulse_download_click", { partner_code: partnerCode });
  },
};
