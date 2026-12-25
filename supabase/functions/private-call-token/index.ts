import { createClient } from "npm:@supabase/supabase-js@2";
import { AccessToken } from "npm:livekit-server-sdk@2.6.1";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const apiKey = Deno.env.get("LIVEKIT_API_KEY");
    const apiSecret = Deno.env.get("LIVEKIT_API_SECRET");
    const livekitUrl = Deno.env.get("LIVEKIT_URL");
    if (!supabaseUrl || !anonKey || !serviceKey || !apiKey || !apiSecret || !livekitUrl) {
      return json({ error: "server configuration incomplete" }, 500);
    }

    const authorization = req.headers.get("Authorization") ?? "";
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authorization } },
    });
    const { data: auth, error: authError } = await userClient.auth.getUser();
    if (authError || !auth.user) return json({ error: "unauthorized" }, 401);

    const body = await req.json().catch(() => ({}));
    const callId = body?.call_id;
    if (typeof callId !== "string" || !callId.trim()) {
      return json({ error: "call_id required" }, 400);
    }

    const admin = createClient(supabaseUrl, serviceKey);
    const { data: call, error: callError } = await admin
      .from("private_call_requests")
      .select("id, caller_id, callee_id, call_status, livekit_room")
      .eq("id", callId)
      .maybeSingle();
    if (callError) return json({ error: "call lookup failed" }, 500);
    if (!call || call.call_status !== "accepted") {
      return json({ error: "call is not accepted" }, 403);
    }

    const userId = auth.user.id;
    if (userId !== call.caller_id && userId !== call.callee_id) {
      return json({ error: "not a call participant" }, 403);
    }

    const { data: friendship, error: friendshipError } = await admin
      .from("friendships")
      .select("id")
      .or(
        `and(user_one.eq.${call.caller_id},user_two.eq.${call.callee_id}),and(user_one.eq.${call.callee_id},user_two.eq.${call.caller_id})`,
      )
      .maybeSingle();
    if (friendshipError) return json({ error: "friendship lookup failed" }, 500);
    if (!friendship) return json({ error: "friends only" }, 403);

    const { data: block } = await admin
      .from("user_blocks")
      .select("id")
      .or(
        `and(blocker_id.eq.${call.caller_id},blocked_id.eq.${call.callee_id}),and(blocker_id.eq.${call.callee_id},blocked_id.eq.${call.caller_id})`,
      )
      .maybeSingle();
    if (block) return json({ error: "call blocked" }, 403);

    const token = new AccessToken(apiKey, apiSecret, {
      identity: userId,
      ttl: "15m",
    });
    token.addGrant({
      room: call.livekit_room,
      roomJoin: true,
      canPublish: true,
      canPublishData: false,
      canSubscribe: true,
    });
    return json({ token: await token.toJwt(), url: livekitUrl, room: call.livekit_room });
  } catch (error) {
    console.error("private call token error", error);
    return json({ error: "call token could not be issued" }, 500);
  }
});
