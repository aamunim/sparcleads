import { handle } from './handler.ts';

Deno.serve((req) =>
  handle(req, {
    env: {
      SUPABASE_URL: Deno.env.get('SUPABASE_URL'),
      SUPABASE_SERVICE_ROLE_KEY: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
      PUSH_SEND_SECRET: Deno.env.get('PUSH_SEND_SECRET'),
      PLATFORM_EMAIL_FROM: Deno.env.get('PLATFORM_EMAIL_FROM'),
      PLATFORM_EMAIL_API_KEY: Deno.env.get('PLATFORM_EMAIL_API_KEY'),
      PLATFORM_SMTP_HOST: Deno.env.get('PLATFORM_SMTP_HOST'),
      PLATFORM_SMTP_PORT: Deno.env.get('PLATFORM_SMTP_PORT'),
      PLATFORM_SMTP_USER: Deno.env.get('PLATFORM_SMTP_USER'),
      PLATFORM_SMTP_PASSWORD: Deno.env.get('PLATFORM_SMTP_PASSWORD'),
    },
    fetch,
    connect: (hostname, port) => Deno.connectTls({ hostname, port }),
    now: () => Date.now(),
    // deno-lint-ignore no-explicit-any
    defer: (work) => (globalThis as any).EdgeRuntime?.waitUntil(work),
  })
);
