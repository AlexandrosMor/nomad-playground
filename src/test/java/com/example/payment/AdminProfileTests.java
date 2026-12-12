package com.example.payment;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.web.servlet.MockMvc;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;
@SpringBootTest @AutoConfigureMockMvc
class AdminProfileTests {
    @Autowired MockMvc mvc;
    @Test void adminEndpointsAreAbsentOutsideLab() throws Exception { mvc.perform(post("/api/v1/admin/readiness/down")).andExpect(status().isNotFound()); }
}
