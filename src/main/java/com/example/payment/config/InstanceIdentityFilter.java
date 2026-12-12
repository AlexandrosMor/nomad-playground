package com.example.payment.config;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;
import java.io.IOException;

@Component
public class InstanceIdentityFilter extends OncePerRequestFilter {
    private final AppProperties properties;
    public InstanceIdentityFilter(AppProperties properties) { this.properties = properties; }
    @Override protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain) throws ServletException, IOException {
        response.setHeader("X-Instance-Id", properties.instanceId());
        response.setHeader("X-App-Version", properties.version());
        chain.doFilter(request, response);
    }
}
