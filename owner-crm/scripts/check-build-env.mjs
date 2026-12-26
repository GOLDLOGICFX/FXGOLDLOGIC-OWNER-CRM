import { loadEnv } from "vite";

const env = loadEnv("production", process.cwd(), "VITE_");

if (
  !env.VITE_SUPABASE_URL?.startsWith("https://") ||
  !env.VITE_SUPABASE_PUBLISHABLE_KEY?.startsWith("sb_publishable_") ||
  env.VITE_SUPABASE_PUBLISHABLE_KEY.includes("REPLACE_ME")
) {
  throw new Error("Missing valid Supabase build configuration. Deployment stopped.");
}

console.log("Supabase build configuration verified.");
