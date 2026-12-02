import { createPrivateKey, createPublicKey } from "node:crypto";
import { readFile } from "node:fs/promises";
import { exportJWK } from "jose";
import { ConfigurationError } from "./config.js";

export async function loadKeys(config) {
  const inline = Boolean(config.privateKeyPem?.trim());
  try {
    const pem = inline
      ? config.privateKeyPem
      : await readFile(config.privateKeyFile, "utf8");
    const privateKey = createPrivateKey(pem);
    const details = privateKey.asymmetricKeyDetails;
    if (
      privateKey.asymmetricKeyType !== "rsa" ||
      details.modulusLength !== 2048 ||
      details.publicExponent !== 65537n
    )
      throw new Error();
    const publicKey = createPublicKey(privateKey);
    const publicJwk = await exportJWK(publicKey);
    return {
      privateKey,
      publicKey,
      jwks: {
        keys: [{ ...publicJwk, kid: config.keyId, use: "sig", alg: "RS256" }],
      },
    };
  } catch {
    const source = inline ? "JWT_PRIVATE_KEY" : "JWT_PRIVATE_KEY_FILE";
    throw new ConfigurationError(
      source +
        " must supply a readable 2048-bit RSA private key with exponent 65537",
    );
  }
}
