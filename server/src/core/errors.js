/** Stable application error codes returned by the API. */
export const ErrorCode = Object.freeze({
  VALIDATION_ERROR: 'VALIDATION_ERROR',
  UNAUTHENTICATED: 'UNAUTHENTICATED',
  INVALID_CREDENTIALS: 'INVALID_CREDENTIALS',
  TOKEN_EXPIRED: 'TOKEN_EXPIRED',
  TOKEN_REVOKED: 'TOKEN_REVOKED',
  FORBIDDEN: 'FORBIDDEN',
  CROSS_DEPARTMENT_DENIED: 'CROSS_DEPARTMENT_DENIED',
  ACCOUNT_NOT_ACTIVE: 'ACCOUNT_NOT_ACTIVE',
  NOT_FOUND: 'NOT_FOUND',
  CONFLICT: 'CONFLICT',
  RATE_LIMITED: 'RATE_LIMITED',
  BOOTSTRAP_DISABLED: 'BOOTSTRAP_DISABLED',
  BOOTSTRAP_INVALID_TOKEN: 'BOOTSTRAP_INVALID_TOKEN',
  QR_INVALID: 'QR_INVALID',
  QR_EXPIRED: 'QR_EXPIRED',
  INTERNAL_ERROR: 'INTERNAL_ERROR',
});

export class AppError extends Error {
  constructor(code, message, status = 400, details = null) {
    super(message);
    this.name = 'AppError';
    this.code = code;
    this.status = status;
    this.details = details;
  }
}

export const Errors = {
  validation: (message, details) => new AppError(ErrorCode.VALIDATION_ERROR, message, 400, details),
  unauthenticated: (message = 'Authentication required') =>
    new AppError(ErrorCode.UNAUTHENTICATED, message, 401),
  invalidCredentials: () =>
    new AppError(ErrorCode.INVALID_CREDENTIALS, 'Invalid email or password', 401),
  tokenExpired: () => new AppError(ErrorCode.TOKEN_EXPIRED, 'Session has expired', 401),
  tokenRevoked: () => new AppError(ErrorCode.TOKEN_REVOKED, 'Session has been revoked', 401),
  forbidden: (message = 'You do not have permission for this action') =>
    new AppError(ErrorCode.FORBIDDEN, message, 403),
  crossDepartment: () =>
    new AppError(ErrorCode.CROSS_DEPARTMENT_DENIED, 'Access to another department is denied', 403),
  accountNotActive: (status) =>
    new AppError(ErrorCode.ACCOUNT_NOT_ACTIVE, `Account is ${status}`, 403),
  notFound: (entity = 'Resource') => new AppError(ErrorCode.NOT_FOUND, `${entity} not found`, 404),
  conflict: (message) => new AppError(ErrorCode.CONFLICT, message, 409),
  rateLimited: () => new AppError(ErrorCode.RATE_LIMITED, 'Too many requests. Try again later', 429),
  bootstrapDisabled: () =>
    new AppError(ErrorCode.BOOTSTRAP_DISABLED, 'System initialization already completed', 409),
  bootstrapInvalidToken: () =>
    new AppError(ErrorCode.BOOTSTRAP_INVALID_TOKEN, 'Invalid bootstrap token', 403),
  qrInvalid: () => new AppError(ErrorCode.QR_INVALID, 'Invalid attendance QR token', 400),
  qrExpired: () => new AppError(ErrorCode.QR_EXPIRED, 'Attendance QR token has expired', 400),
};
