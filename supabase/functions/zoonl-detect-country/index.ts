const countryNames = new Intl.DisplayNames(["en"], { type: "region" });

Deno.serve((request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
      },
    });
  }

  if (request.method !== "POST") {
    return Response.json({ error: "Method not allowed" }, { status: 405 });
  }

  // Cloudflare supplies this country code from the request IP at the edge.
  // The client cannot choose or submit a country value.
  const countryCode = (request.headers.get("cf-ipcountry") ?? "")
    .trim()
    .toUpperCase();

  if (!/^[A-Z]{2}$/.test(countryCode) || countryCode === "XX" || countryCode === "T1") {
    return Response.json(
      { error: "Country could not be detected from the network." },
      {
        status: 503,
        headers: { "Cache-Control": "no-store" },
      },
    );
  }

  const countryName = countryNames.of(countryCode) ?? countryCode;
  return Response.json(
    { country_code: countryCode, country_name: countryName },
    {
      status: 200,
      headers: {
        "Cache-Control": "no-store",
        "Access-Control-Allow-Origin": "*",
      },
    },
  );
});
