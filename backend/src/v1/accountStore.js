/** Rows that say something about a person: [table, columns with the account's id]. */
const PERSONAL = [
  ['auth_sessions', 'user_id'],
  ['cricket_profiles', 'user_id'],
  ['user_favourite_teams', 'user_id'],
  ['user_favourite_players', 'user_id', 'player_user_id'],
  ['user_cricket_interests', 'user_id'],
  ['user_tournament_interests', 'user_id'],
  ['group_members', 'user_id'],
  ['follows', 'follower_id', 'following_id'],
  ['user_blocks', 'blocker_id', 'blocked_id'],
  ['user_mutes', 'muter_id', 'muted_id'],
  ['dismissed_suggestions', 'user_id', 'dismissed_user_id'],
  ['user_discovery_settings', 'user_id'],
  ['recommendation_events', 'user_id', 'target_user_id'],
  ['recommendation_impressions', 'user_id', 'target_user_id'],
  ['notifications', 'user_id'],
  ['notification_outbox', 'recipient_user_id'],
  ['user_notification_preferences', 'user_id'],
  ['whatsapp_consents', 'user_id'],
  ['broadcast_devices', 'user_id'],
  ['scorer_leases', 'scorer_user_id'],
  ['match_scorers', 'user_id'],
  ['team_memberships', 'user_id'],
  ['player_claims', 'user_id'],
  ['tournament_members', 'user_id'],
  ['tournament_follows', 'user_id'],
  ['conversations', 'requester_id', 'organiser_id'],
  ['message_request_log', 'user_id'],
  ['organiser_reviews', 'organiser_user_id', 'reviewer_user_id'],
  ['community_profiles', 'user_id'],
  ['community_role_stats', 'user_id'],
  ['community_places', 'owner_user_id'],
  ['story_marks', 'user_id'],
  ['stories', 'user_id'],
  ['post_reactions', 'user_id'],
  ['post_comments', 'user_id'],
  ['posts', 'user_id'],
];

/** Rows found by the phone number instead of the account. */
const BY_PHONE = [
  ['otp_challenges', 'phone_e164'],
  ['whatsapp_messages', 'phone'],
  ['team_invitations', 'phone_e164'],
  ['tournament_invitations', 'phone_e164'],
];

/** What stays of an account: a row that matches and teams can still point at. */
export const deletedAccount = (id) => ({
  name: 'Deleted account',
  email: `deleted_${id}@deleted.actiscore.local`,
  username: `deleted_${id}`.toLowerCase(),
});

export function createAccountStore({ pool }) {
  return {
    /**
     * Wipes an account. Returns the storage paths of its profile photos, covers and
     * stories, which the caller removes.
     */
    async deleteAccount(userId, timestamp) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const found = await client.query('SELECT phone_e164 FROM users WHERE id = $1 FOR UPDATE', [userId]);
        const phone = found.rows[0]?.phone_e164;
        for (const [table, ...columns] of PERSONAL) {
          await client.query(`DELETE FROM ${table} WHERE ${columns.map((column) => `${column} = $1`).join(' OR ')}`, [userId]);
        }
        if (phone) {
          for (const [table, column] of BY_PHONE) {
            await client.query(`DELETE FROM ${table} WHERE ${column} IN ($1, $2)`, [phone, phone.replace(/\D/g, '')]);
          }
        }
        const photos = await client.query(
          `DELETE FROM pictures WHERE owner_user_id = $1 AND kind IN ('avatar', 'cover', 'story') RETURNING path`,
          [userId],
        );
        const left = deletedAccount(userId);
        await client.query(
          `UPDATE users
              SET name = $2, email = $3, username = $4, password_hash = '!', phone_e164 = NULL, phone_verified_at = NULL,
                  avatar_url = '', cover_url = '', bio = '', city = '', is_private = 1, deleted_at = $5
            WHERE id = $1`,
          [userId, left.name, left.email, left.username, timestamp],
        );
        await client.query('COMMIT');
        return photos.rows.map((row) => row.path);
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },
  };
}
