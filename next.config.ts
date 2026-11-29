import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  // Necesario para que el Dockerfile use el servidor standalone.
  output: "standalone",
  experimental: {
    serverActions: {
      bodySizeLimit: "50mb",
    },
  },
  images: {
    remotePatterns: [
      {
        protocol: "https",
        hostname: "**",
      },
    ],
  },
};

export default nextConfig;
