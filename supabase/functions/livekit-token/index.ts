import { createClient } from "npm:@supabase/supabase-js@2";
import { AccessToken } from "npm:livekit-server-sdk@2.6.1";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

Deno.serve(async (req: Request) => {
  try {
    if (req.method !== "POST") return json({ error: "method not allowed" }, 405);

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
    const { data: authData, error: authError } = await userClient.auth.getUser();
    if (authError || !authData.user) return json({ error: "unauthorized" }, 401);

    const body = await req.json().catch(() => ({}));
    const admin = createClient(supabaseUrl, serviceKey);

    // PK uses a dedicated room shared by accepted participants.
    if (body?.pk_battle_id !== undefined && body?.pk_battle_id !== null) {
      const battleId = Number(body.pk_battle_id);
      if (!Number.isSafeInteger(battleId) || battleId <= 0) {
        return json({ error: "invalid pk_battle_id" }, 400);
      }
      const userId = authData.user.id;
      const { data: battle, error: battleError } = await admin
        .from("pk_battles")
        .select("id, battle_status")
        .eq("id", battleId)
        .maybeSingle();
      if (battleError) return json({ error: "PK battle lookup failed" }, 500);
      if (!battle || !["waiting", "active"].includes(battle.battle_status)) {
        return json({ error: "PK battle is not available" }, 404);
      }
      const { data: participant, error: participantError } = await admin
        .from("pk_participants")
        .select("id")
        .eq("battle_id", battleId)
        .eq("user_id", userId)
        .maybeSingle();
      if (participantError) return json({ error: "PK participant lookup failed" }, 500);
      const isParticipant = !!participant;

      // Public viewers may subscribe only while the match is active and only
      // when they are watching a live room owned by one of its PK participants.
      if (!isParticipant) {
        if (battle.battle_status !== "active") {
          return json({ error: "spectators can only join an active PK" }, 403);
        }
        const watchRoomId = typeof body?.watch_room_id === "string"
          ? body.watch_room_id.trim()
          : "";
        if (!watchRoomId) return json({ error: "watch_room_id required for spectators" }, 400);

        const { data: watchRoom, error: watchRoomError } = await admin
          .from("live_rooms")
          .select("id, owner_id, is_live, is_private, is_locked")
          .eq("id", watchRoomId)
          .maybeSingle();
        if (watchRoomError) return json({ error: "watch room lookup failed" }, 500);
        if (!watchRoom || watchRoom.is_live !== true) {
          return json({ error: "watch room is not live" }, 404);
        }

        const { data: roomParticipant, error: roomParticipantError } = await admin
          .from("pk_participants")
          .select("id")
          .eq("battle_id", battleId)
          .eq("user_id", watchRoom.owner_id)
          .maybeSingle();
        if (roomParticipantError) return json({ error: "PK room owner lookup failed" }, 500);
        if (!roomParticipant) return json({ error: "watch room is not part of this PK" }, 403);

        // Do not let the PK subscribe token bypass a private or locked room.
        if (watchRoom.is_private || watchRoom.is_locked) {
          const { data: member, error: memberError } = await admin
            .from("live_room_members")
            .select("id")
            .eq("room_id", watchRoom.id)
            .eq("user_id", userId)
            .maybeSingle();
          if (memberError) return json({ error: "room membership lookup failed" }, 500);

          const { data: guestSeat, error: guestSeatError } = await admin
            .from("room_guest_seats")
            .select("id")
            .eq("room_id", watchRoom.id)
            .eq("user_id", userId)
            .eq("seat_status", "occupied")
            .maybeSingle();
          if (guestSeatError) return json({ error: "room guest lookup failed" }, 500);
          if (!member && !guestSeat) return json({ error: "not allowed to watch this PK" }, 403);
        }
      }

      const pkRoomName = `zoonl-pk-${battleId}`;
      const token = new AccessToken(apiKey, apiSecret, {
        identity: userId,
        ttl: "2h",
      });
      token.addGrant({
        room: pkRoomName,
        roomJoin: true,
        canPublish: isParticipant,
        canPublishData: isParticipant,
        canSubscribe: true,
      });
      return json({
        token: await token.toJwt(),
        url: livekitUrl,
        is_pk: true,
        is_pk_spectator: !isParticipant,
        room_name: pkRoomName,
      });
    }

    const roomId = body?.room_id;
    if (typeof roomId !== "string" || roomId.trim().length === 0) {
      return json({ error: "room_id required" }, 400);
    }
    const { data: room, error: roomError } = await admin
      .from("live_rooms")
      .select("id, owner_id, is_live, is_private, is_locked")
      .eq("id", roomId)
      .maybeSingle();
    if (roomError) return json({ error: "room lookup failed" }, 500);
    if (!room || room.is_live !== true) return json({ error: "room not live" }, 404);

    const userId = authData.user.id;
    const isHost = room.owner_id === userId;
    const { data: guestSeat, error: seatError } = await admin
      .from("room_guest_seats")
      .select("id, seat_number, is_video_enabled, is_audio_enabled")
      .eq("room_id", room.id)
      .eq("user_id", userId)
      .eq("seat_status", "occupied")
      .maybeSingle();
    if (seatError) return json({ error: "guest seat lookup failed" }, 500);
    const isGuest = !!guestSeat;

    if (!isHost && (room.is_private || room.is_locked)) {
      const { data: member } = await admin
        .from("live_room_members")
        .select("id")
        .eq("room_id", room.id)
        .eq("user_id", userId)
        .maybeSingle();
      if (!member && !isGuest) return json({ error: "not allowed" }, 403);
    }

    // Record a separate room-entry event. Do not add public viewers to
    // live_room_members: that table also grants access to locked rooms.
    const { data: activeStyle } = await admin
      .from("zoonl_live_active_styles")
      .select("active_entry_code")
      .eq("user_id", userId)
      .maybeSingle();
    const candidateEntryCode = activeStyle?.active_entry_code ?? null;
    let entryCode: string | null = null;
    if (candidateEntryCode) {
      const { data: equippedEntry } = await admin
        .from("zoonl_live_user_baggage")
        .select("expires_at")
        .eq("project_name", "ZOONL LIVE")
        .eq("user_id", userId)
        .eq("zoonl_item_code", candidateEntryCode)
        .eq("item_type", "ENTRY_EFFECT")
        .eq("is_equipped", true)
        .maybeSingle();
      const expiresAt = equippedEntry?.expires_at
        ? new Date(equippedEntry.expires_at).getTime()
        : null;
      if (equippedEntry && (expiresAt === null || expiresAt > Date.now())) {
        entryCode = candidateEntryCode;
      }
    }
    const { error: entryError } = await admin
      .from("live_room_entry_events")
      .insert({
        room_id: room.id,
        user_id: userId,
        entry_code: entryCode,
      });
    if (entryError) console.error("room entry event not recorded", entryError.message);

    const token = new AccessToken(apiKey, apiSecret, {
      identity: userId,
      ttl: "2h",
    });
    token.addGrant({
      room: room.id,
      roomJoin: true,
      canPublish: isHost || isGuest,
      canPublishData: false,
      canSubscribe: true,
    });

    return json({
      token: await token.toJwt(),
      url: livekitUrl,
      is_host: isHost,
      is_guest: isGuest,
      seat_id: guestSeat?.id ?? null,
      seat_number: guestSeat?.seat_number ?? null,
      can_use_audio: isHost || isGuest,
      audio_enabled: isHost || guestSeat?.is_audio_enabled === true,
      video_enabled: isHost || guestSeat?.is_video_enabled === true,
    });
  } catch (error) {
    return json({ error: String(error) }, 500);
  }
});
