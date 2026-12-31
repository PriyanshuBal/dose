/**
 * MedPulse Website Configuration
 * Edit values here anytime without touching HTML or CSS.
 */
window.MEDPULSE_CONFIG = {
  appName: "Dose",
  tagline: "Every dose, on time. Peace of mind for every family.",
  subheadline:
    "A calm, private medication companion built for real life — scan your medicine strip, receive reliable reminders, keep loved ones informed with your consent, and bring clear health records to every doctor visit.",
  version: "v1.0.6",
  directApkUrl:
    "https://github.com/PriyanshuBal/medication-reminder-app/releases/download/v1.0.6/app-release.apk",
  latestReleaseApi:
    "https://api.github.com/repos/PriyanshuBal/medication-reminder-app/releases/latest",
  apkFileName: "Dose-v1.0.6.apk",
  contactEmail: "balpriyanshu02@gmail.com",
  onTrackDownloadClick(partnerCode) {
    if (typeof window.gtag === "function") {
      window.gtag("event", "apk_download_click", { partner_code: partnerCode });
    }
    console.info("medpulse_download_click", { partner_code: partnerCode });
  },
};
