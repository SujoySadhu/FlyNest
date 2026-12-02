import { hashPassword } from "./passwords.js";

export async function seedAdmin(users, config) {
  if (await users.credentials(config.adminEmail)) return;
  const hash = await hashPassword(config.adminPassword, config.bcryptCost);
  await users.createAdmin(config.adminEmail, config.adminFullName, hash);
}
