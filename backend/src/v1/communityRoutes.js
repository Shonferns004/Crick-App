import { randomBytes } from 'node:crypto';
import { ApiError, asyncRoute, validateInt, validateString } from './http.js';
import { isAdmin } from './policy.js';

const rid = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;
const POST_KINDS = new Set(['community', 'looking']);
const REPORT_ENTITIES = new Set(['post', 'comment', 'user']);

const mapPost = (row) => ({
  id: row.id,
  kind: row.kind,
  author: row.author,
  title: row.title,
  body: row.body,
  tag: row.tag || null,
  likes: Number(row.likes || 0),
  commentCount: Number(row.comment_count ?? 0),
  createdAt: Number(row.created_at || 0),
});
const mapComment = (row) => ({
  id: row.id,
  postId: row.post_id,
  authorName: row.author_name || '',
  body: row.body,
  createdAt: Number(row.created_at || 0),
});
const mapStreamPublic = (row) => ({
  id: row.id,
  matchId: row.match_id || null,
  title: row.title || '',
  provider: row.provider || 'external',
  playbackUrl: row.playback_url,
  posterUrl: row.poster_url || '',
  status: row.status,
  updatedAt: Number(row.updated_at || 0),
});

export function registerCommunityRoutes(router, { store, requireAuth, audit, now }) {
  /* ---------------------------------------------------------------- posts */

  router.get(
    '/posts',
    asyncRoute(async (req, res) => {
      const kind = req.query.kind ? String(req.query.kind) : null;
      if (kind && !POST_KINDS.has(kind)) throw ApiError.validation('Unknown post kind', { field: 'kind' });
      const limit = Math.max(1, Math.min(50, Number(req.query.limit) || 20));
      const rows = await store.listPosts({ kind, limit });
      res.json({ items: rows.map(mapPost) });
    }),
  );

  router.post(
    '/posts',
    requireAuth,
    asyncRoute(async (req, res) => {
      const body = req.body || {};
      const kind = String(body.kind || 'community');
      if (!POST_KINDS.has(kind)) throw ApiError.validation('kind must be community or looking', { field: 'kind' });
      const title = validateString(body.title, 'title', { min: 2, max: 120 });
      const text = validateString(body.body, 'body', { min: 2, max: 2000 });
      const tag = body.tag ? validateString(String(body.tag), 'tag', { min: 1, max: 24 }) : null;
      const user = await store.findUserById(req.user.sub);
      const row = await store.insertPost({
        id: rid('p'),
        kind,
        author: user?.name || 'Player',
        title,
        body: text,
        tag,
        user_id: req.user.sub,
        created_at: now(),
      });
      await audit(req, 'post.created', 'post', row.id, { kind });
      res.status(201).json({ post: mapPost(row) });
    }),
  );

  router.get(
    '/posts/:id',
    asyncRoute(async (req, res) => {
      const post = await store.getPost(String(req.params.id));
      if (!post || Number(post.hidden) === 1) throw ApiError.notFound('Post not found');
      const comments = await store.listComments(post.id);
      res.json({
        post: mapPost({ ...post, comment_count: comments.length }),
        comments: comments.map(mapComment),
      });
    }),
  );

  router.delete(
    '/posts/:id',
    requireAuth,
    asyncRoute(async (req, res) => {
      const post = await store.getPost(String(req.params.id));
      if (!post || Number(post.hidden) === 1) throw ApiError.notFound('Post not found');
      if (!isAdmin(req.user) && post.user_id !== req.user.sub) {
        throw ApiError.forbidden('Only the author can delete this post');
      }
      await store.hidePost(post.id, req.user.sub, now());
      await audit(req, 'post.deleted', 'post', post.id);
      res.json({ ok: true });
    }),
  );

  router.post(
    '/posts/:id/like',
    requireAuth,
    asyncRoute(async (req, res) => {
      const post = await store.getPost(String(req.params.id));
      if (!post || Number(post.hidden) === 1) throw ApiError.notFound('Post not found');
      const result = await store.togglePostReaction(post.id, req.user.sub, now());
      res.json(result);
    }),
  );

  router.get(
    '/posts/:id/comments',
    asyncRoute(async (req, res) => {
      const post = await store.getPost(String(req.params.id));
      if (!post || Number(post.hidden) === 1) throw ApiError.notFound('Post not found');
      const rows = await store.listComments(post.id);
      res.json({ items: rows.map(mapComment) });
    }),
  );

  router.post(
    '/posts/:id/comments',
    requireAuth,
    asyncRoute(async (req, res) => {
      const post = await store.getPost(String(req.params.id));
      if (!post || Number(post.hidden) === 1) throw ApiError.notFound('Post not found');
      const text = validateString(req.body?.body, 'body', { min: 1, max: 1000 });
      const user = await store.findUserById(req.user.sub);
      const row = await store.insertComment({
        id: rid('cmt'),
        post_id: post.id,
        user_id: req.user.sub,
        author_name: user?.name || 'Player',
        body: text,
        created_at: now(),
      });
      await audit(req, 'comment.created', 'post', post.id, { commentId: row.id });
      res.status(201).json({ comment: mapComment(row) });
    }),
  );

  router.delete(
    '/comments/:id',
    requireAuth,
    asyncRoute(async (req, res) => {
      const comment = await store.getComment(String(req.params.id));
      if (!comment || Number(comment.hidden) === 1) throw ApiError.notFound('Comment not found');
      if (!isAdmin(req.user) && comment.user_id !== req.user.sub) {
        throw ApiError.forbidden('Only the author can delete this comment');
      }
      await store.hideComment(comment.id);
      await audit(req, 'comment.deleted', 'post', comment.post_id, { commentId: comment.id });
      res.json({ ok: true });
    }),
  );

  /* -------------------------------------------------------------- reports */

  router.post(
    '/reports',
    requireAuth,
    asyncRoute(async (req, res) => {
      const body = req.body || {};
      const entityType = String(body.entityType || '').toLowerCase();
      if (!REPORT_ENTITIES.has(entityType)) {
        throw ApiError.validation('entityType must be post, comment or user', { field: 'entityType' });
      }
      const entityId = validateString(String(body.entityId ?? ''), 'entityId', { min: 1, max: 100 });
      const reason = body.reason ? validateString(String(body.reason), 'reason', { min: 1, max: 300 }) : '';
      let exists = false;
      if (entityType === 'post') {
        const post = await store.getPost(entityId);
        exists = Boolean(post && Number(post.hidden) === 0);
      } else if (entityType === 'comment') {
        const comment = await store.getComment(entityId);
        exists = Boolean(comment && Number(comment.hidden) === 0);
      } else {
        exists = Boolean(await store.findUserById(entityId));
      }
      if (!exists) throw ApiError.notFound('Reported content not found');
      const duplicate = await store.findOpenReport(entityType, entityId, req.user.sub);
      if (duplicate) throw ApiError.conflict('ALREADY_REPORTED', 'You already reported this content');
      const row = await store.insertReport({
        id: rid('rep'),
        entity_type: entityType,
        entity_id: entityId,
        reporter_user_id: req.user.sub,
        reason,
        created_at: now(),
      });
      await audit(req, 'content.reported', entityType, entityId, { reportId: row.id });
      res.status(201).json({
        report: {
          id: row.id,
          entityType: row.entity_type,
          entityId: row.entity_id,
          status: row.status,
          createdAt: Number(row.created_at),
        },
      });
    }),
  );

  /* ---------------------------------------------------------------- store */

  router.get(
    '/products',
    asyncRoute(async (_req, res) => {
      const rows = await store.listProducts();
      res.json({
        items: rows.map((p) => ({
          id: p.id,
          name: p.name,
          category: p.category,
          price: Number(p.price),
          icon: p.icon || '',
        })),
      });
    }),
  );

  router.post(
    '/orders',
    requireAuth,
    asyncRoute(async (req, res) => {
      const rawItems = req.body?.items;
      if (!Array.isArray(rawItems) || !rawItems.length || rawItems.length > 50) {
        throw ApiError.validation('items must contain 1-50 products', { field: 'items' });
      }
      const quantities = new Map();
      for (let i = 0; i < rawItems.length; i += 1) {
        const item = rawItems[i];
        if (!item || typeof item !== 'object') throw ApiError.validation('Invalid item', { field: 'items', index: i });
        const productId = validateString(String(item.productId ?? ''), 'productId', { min: 1, max: 80 });
        const quantity = validateInt(item.quantity ?? 1, 'quantity', { min: 1, max: 20 });
        quantities.set(productId, (quantities.get(productId) || 0) + quantity);
      }
      const products = await store.getProductsByIds([...quantities.keys()]);
      const byId = new Map(products.map((p) => [p.id, p]));
      if (byId.size !== quantities.size) {
        throw ApiError.validation('One or more products do not exist', { field: 'items' });
      }
      let total = 0;
      const items = [];
      const legacyItems = [];
      for (const [productId, quantity] of quantities) {
        const product = byId.get(productId);
        const unitPrice = Number(product.price);
        total += unitPrice * quantity;
        items.push({
          id: rid('oi'),
          product_id: product.id,
          name: product.name,
          unit_price: unitPrice,
          quantity,
        });
        legacyItems.push({ productId: product.id, name: product.name, price: unitPrice, quantity });
      }
      const timestamp = now();
      const { order } = await store.createOrderWithItems(
        {
          id: rid('ord'),
          user_id: req.user.sub,
          total,
          items_json: legacyItems,
          status: 'placed',
          payment_mode: 'demo',
          created_at: timestamp,
        },
        items,
      );
      await audit(req, 'order.placed', 'order', order.id, { total, itemCount: items.length });
      res.status(201).json({
        order: {
          id: order.id,
          total: Number(order.total),
          status: order.status,
          paymentMode: order.payment_mode,
          demoCheckout: true,
          createdAt: Number(order.created_at),
          items: items.map((i) => ({
            productId: i.product_id,
            name: i.name,
            unitPrice: i.unit_price,
            quantity: i.quantity,
            lineTotal: i.unit_price * i.quantity,
          })),
        },
        note: 'Demo checkout only — no payment was taken and no paid entitlement was granted.',
      });
    }),
  );

  router.get(
    '/me/orders',
    requireAuth,
    asyncRoute(async (req, res) => {
      const orders = await store.listOrdersByUser(req.user.sub);
      const items = [];
      for (const order of orders) {
        const lines = await store.listOrderItems(order.id);
        items.push({
          id: order.id,
          total: Number(order.total),
          status: order.status || 'placed',
          paymentMode: order.payment_mode || 'demo',
          demoCheckout: true,
          createdAt: Number(order.created_at),
          items: lines.map((i) => ({
            productId: i.product_id,
            name: i.name,
            unitPrice: Number(i.unit_price),
            quantity: Number(i.quantity),
          })),
        });
      }
      res.json({ items });
    }),
  );

  router.get(
    '/me/entitlements',
    requireAuth,
    asyncRoute(async (req, res) => {
      const rows = await store.listUserEntitlements(req.user.sub);
      res.json({
        items: rows.map((r) => ({
          key: r.entitlement_key,
          source: r.source,
          status: r.status,
          grantedAt: Number(r.granted_at),
        })),
      });
    }),
  );

  /* ---------------------------------------------------------------- watch */

  router.get(
    '/streams',
    asyncRoute(async (_req, res) => {
      const rows = await store.listStreams({ liveOnly: true });
      res.json({ items: rows.map(mapStreamPublic) });
    }),
  );

  router.get(
    '/streams/:id',
    asyncRoute(async (req, res) => {
      const row = await store.getStream(String(req.params.id));
      if (!row) throw ApiError.notFound('Stream not found');
      res.json({ stream: mapStreamPublic(row) });
    }),
  );
}
