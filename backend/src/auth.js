const jwt = require('jsonwebtoken');

function getJwtSecret() {
  const secret = process.env.JWT_SECRET;
  if (!secret || secret.length < 32) {
    throw new Error('JWT_SECRET must be set to at least 32 characters.');
  }
  return secret;
}

function assertJwtSecret() {
  getJwtSecret();
}

function createToken(userId) {
  return jwt.sign({ sub: userId }, getJwtSecret(), { expiresIn: '1h' });
}

function requireAuth(req, res, next) {
  const authorization = req.get('authorization') || '';
  const match = authorization.match(/^Bearer (.+)$/i);
  if (!match) {
    return res.status(401).json({ error: 'Authentication required.' });
  }

  try {
    const payload = jwt.verify(match[1], getJwtSecret());
    if (typeof payload.sub !== 'string') {
      return res.status(401).json({ error: 'Invalid authentication token.' });
    }
    req.userId = payload.sub;
    return next();
  } catch {
    return res.status(401).json({ error: 'Invalid or expired authentication token.' });
  }
}

module.exports = { assertJwtSecret, createToken, requireAuth };

