// Check the API deployment's own configuration. Never print credentials or choices.
import { Client } from "pg";
import { requireEnv } from "../api/src/config/env.ts";
import { sharedMessagingEnabled } from "../api/src/features/messaging/messaging.config.ts";

async function checkVersion() {
  const client = new Client({ connectionString: requireEnv("DATABASE_URL"), connectionTimeoutMillis: 10000 });
  try {
    await client.connect();
    const { rows: [row] } = await client.query("SHOW server_version_num");
    const version = Number(row.server_version_num);
    console.log("PostgreSQL server_version_num:", version);
    if (!(version >= 110000)) throw Error("Unsupported trigger syntax");
  } finally {
    await client.end();
  }
}

async function checkDeployment() {
  const { prisma } = await import("../api/src/lib/prisma.ts");
  const { checkMessaging } = await import("../api/src/features/messaging/messaging-backfill.service.ts");
  try {
    if (!prisma.almostChoice) {
      console.error("The generated Prisma client is missing AlmostChoice. Run npm run prisma:generate.");
      return false;
    }
    const checks = await prisma.$transaction(async tx => {
      await tx.$executeRaw`SET TRANSACTION READ ONLY`;
      const [schema] = await tx.$queryRaw`
        SELECT EXISTS (
          SELECT 1 FROM "_prisma_migrations"
          WHERE migration_name = '20261215010000_almost_choices'
            AND finished_at IS NOT NULL AND rolled_back_at IS NULL
        ) AS migrated,
        to_regclass('"AlmostChoice"') IS NOT NULL AS "choicesTable",
        EXISTS (
          SELECT 1 FROM pg_trigger
          WHERE tgrelid = to_regclass('"ChatConversation"')
            AND tgname = 'clear_almost_choices' AND tgenabled IN ('O', 'A')
        ) AS "cleanupTrigger"`;
      const counts = await checkMessaging(tx);
      return {
        ...schema, sharedMessaging: sharedMessagingEnabled(),
        messagingIntegrity: !counts.unassociatedMessages && !counts.invalidMessageAssociations &&
          !counts.invalidConversations && !counts.activeRelationshipsWithoutChat,
      };
    }, { timeout: 30000 });
    console.log(checks);
    return Object.values(checks).every(value => value === true);
  } finally {
    await prisma.$disconnect();
  }
}

try {
  const args = process.argv.slice(2);
  if (args.length && (args.length !== 1 || args[0] !== "--before-migrate")) {
    console.error("Usage: npm run check:almost [-- --before-migrate]");
    process.exitCode = 1;
  } else {
    await checkVersion();
    const enabled = process.env.ALMOST_QUESTION_ENABLED === "true";
    console.log("Almost Question enabled:", enabled);
    if (args.length ? enabled : !await checkDeployment()) {
      console.error("Stop rollout. Review the Almost Question deployment steps.");
      process.exitCode = 1;
    }
  }
} catch {
  console.error("Check failed. Verify the deployment database, PostgreSQL version, migrations and client generation.");
  process.exitCode = 1;
}
