/**
 * MedPulse Website Configuration
 * Edit values here anytime to update the landing page without touching HTML/CSS.
 */
window.MEDPULSE_CONFIG = {
  appName: "MedPulse",
  tagline: "Never miss a dose.",
  subheadline:
    "Calm, privacy-first medication reminders for patients, families, and clinics. Scan medicine strips, get exact lock-screen alarms, sync across every device, and share doctor-ready PDF reports.",
  version: "v1.0.0",
  releasePageUrl:
    "https://github.com/PriyanshuBal/medication-reminder-app/releases/latest",
  githubRepoUrl: "https://github.com/PriyanshuBal/medication-reminder-app",
  // Replace with your live analytics endpoint or gtag call when ready.
  // Strictly non-PII: only { partner_code, event } is ever passed.
  onTrackDownloadClick(partnerCode) {
    if (typeof window.gtag === "function") {
      window.gtag("event", "apk_download_click", { partner_code: partnerCode });
    }
    console.info("medpulse_download_click", { partner_code: partnerCode });
  },
};
