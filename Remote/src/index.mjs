import { OAuthError, OAuthProvider } from "@cloudflare/workers-oauth-provider";
import { DAY, now, validSession, scope } from "./security.mjs";
import { handleMcp } from "./tools.mjs";
import { awayHandler } from "./away.mjs";
import { authHandler } from "./consent.mjs";

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (url.origin !== env.ORIGIN || url.protocol !== "https:") return new Response(null,{status:404});
    if (url.pathname.startsWith("/mcp") && url.pathname !== "/mcp") return new Response(null,{status:404});
    if (url.pathname === "/away" || url.pathname.startsWith("/away/")) return awayHandler(request, env);
    const resource = env.ORIGIN + "/mcp";
    const provider = new OAuthProvider({
      apiRoute:"/mcp", apiHandler:{fetch:handleMcp}, defaultHandler:{fetch:authHandler},
      authorizeEndpoint:"/authorize", tokenEndpoint:"/oauth/token", clientRegistrationEndpoint:"/oauth/register",
      clientIdMetadataDocumentEnabled:true, clientRegistrationTTL:30*DAY,
      resourceMetadata:{resource,authorization_servers:[env.ORIGIN]},
      scopesSupported:[scope,"offline_access"], requiredScopes:[scope],
      accessTokenTTL:900, refreshTokenTTL:DAY,
      tokenExchangeCallback(options) {
        const {props,env} = options;
        const seconds = now();
        if (!validSession(props,env,seconds) || options.resource !== resource || props.expiresAt - seconds < 60) {
          throw new OAuthError("invalid_grant",{description:"Sign in to MissionX again."});
        }
        const remaining = props.expiresAt - seconds;
        return {accessTokenTTL:Math.min(900,remaining),refreshTokenTTL:remaining};
      }
    });
    return provider.fetch(request,env,ctx);
  }
};
