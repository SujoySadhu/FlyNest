export const jwksPath = "/.well-known/jwks.json";

export function addJwksRoute(app, keys) {
  app.get(jwksPath, (req, res) =>
    res.set("Cache-Control", "public, max-age=600").json(keys.jwks),
  );
}
