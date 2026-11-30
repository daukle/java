package com.example;

import java.io.IOException;
import java.io.Writer;
import java.util.Set;
import javax.annotation.processing.AbstractProcessor;
import javax.annotation.processing.RoundEnvironment;
import javax.annotation.processing.SupportedAnnotationTypes;
import javax.lang.model.SourceVersion;
import javax.lang.model.element.TypeElement;

@SupportedAnnotationTypes("*")
public final class GeneratingProcessor extends AbstractProcessor {
    private boolean generated;

    @Override
    public SourceVersion getSupportedSourceVersion() {
        return SourceVersion.latestSupported();
    }

    @Override
    public boolean process(Set<? extends TypeElement> annotations, RoundEnvironment round) {
        if (generated) {
            return false;
        }
        generated = true;
        try (Writer writer = processingEnv.getFiler()
                .createSourceFile("com.example.Generated").openWriter()) {
            writer.write("package com.example;\npublic final class Generated {\n"
                    + "    public static final String VALUE = \"generated\";\n}\n");
        } catch (IOException failure) {
            throw new IllegalStateException(failure);
        }
        return false;
    }
}
