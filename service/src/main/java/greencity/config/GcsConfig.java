package greencity.config;

import com.google.cloud.storage.Storage;
import com.google.cloud.storage.StorageOptions;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Google Cloud Storage client for database backups. Uses Application Default
 * Credentials: Workload Identity on GKE, {@code gcloud auth
 * application-default login} locally. No key files.
 */
@Configuration
public class GcsConfig {
    /**
     * Creates the Storage client only when backups are enabled.
     *
     * @return {@link Storage}
     */
    @Bean
    @ConditionalOnProperty(name = "greencity.backup.enabled", havingValue = "true")
    public Storage storage() {
        return StorageOptions.getDefaultInstance().getService();
    }
}
