const profileColumns = "id, email, full_name, role, created_at";

export function createUsers(db) {
  async function insert(email, fullName, hash, role) {
    const result = await db.query(
      `INSERT INTO users (email, full_name, password_hash, role)
       VALUES (lower($1), $2, $3, $4)
       ON CONFLICT (lower(email)) DO NOTHING
       RETURNING ${profileColumns}`,
      [email, fullName, hash, role],
    );
    return result.rows[0];
  }
  return {
    createCustomer: (email, fullName, hash) =>
      insert(email, fullName, hash, "customer"),
    createAdmin: (email, fullName, hash) =>
      insert(email, fullName, hash, "admin"),
    async credentials(email) {
      const result = await db.query(
        "SELECT id, email, full_name, role, password_hash FROM users WHERE lower(email) = lower($1)",
        [email],
      );
      return result.rows[0];
    },
    async profile(id) {
      const result = await db.query(
        `SELECT ${profileColumns} FROM users WHERE id = $1`,
        [id],
      );
      return result.rows[0];
    },
  };
}
