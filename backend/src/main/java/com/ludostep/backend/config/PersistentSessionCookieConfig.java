package com.ludostep.backend.config;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.session.web.http.CookieSerializer;
import org.springframework.session.web.http.DefaultCookieSerializer;

/**
 * Keeps the existing JSESSIONID contract used by the Flutter ApiClient while
 * making the cookie persistent for 30 days. Spring Session JDBC stores the
 * corresponding server-side session in PostgreSQL.
 */
@Configuration
public class PersistentSessionCookieConfig {

    private static final int SESSION_COOKIE_MAX_AGE_SECONDS = 30 * 24 * 60 * 60;

    @Bean
    CookieSerializer cookieSerializer() {
        DefaultCookieSerializer serializer = new DefaultCookieSerializer();
        serializer.setCookieName("JSESSIONID");
        serializer.setCookiePath("/");
        serializer.setCookieMaxAge(SESSION_COOKIE_MAX_AGE_SECONDS);
        serializer.setSameSite("Lax");
        // DefaultCookieSerializer uses the request's HTTPS state for Secure.
        // Local HTTP debug remains usable; HTTPS deployments get Secure cookies.
        return serializer;
    }
}
