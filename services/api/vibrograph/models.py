from typing import Literal

from pydantic import BaseModel, Field, field_validator, model_validator


class Part(BaseModel):
    label: str = Field(default="", max_length=120)
    description: str = Field(default="", max_length=4000)
    selection: list[int] = Field(
        description="Flattened row-major raster selection as sorted start/length pairs."
    )


class DiagramMetadata(BaseModel):
    id: str = Field(pattern=r"^[a-z0-9][a-z0-9-]{0,63}$")
    title: str = Field(min_length=1, max_length=200)
    subject: str = Field(min_length=1, max_length=100)
    chapter: str = Field(default="", max_length=200)
    grades: list[str] = Field(min_length=1, max_length=12)
    aliases: list[str] = Field(default_factory=list, max_length=30)

    @field_validator("grades")
    @classmethod
    def numeric_grades(cls, grades):
        if any(
            not g.isascii() or not g.isdigit() or not 1 <= int(g) <= 12 for g in grades
        ):
            raise ValueError("Grades must be between 1 and 12")
        return sorted(set(grades), key=int)


class RasterDiagram(BaseModel):
    width: int = Field(ge=1, le=1536)
    height: int = Field(ge=1, le=1536)
    image: str = Field(
        max_length=3_000_000, description="Original image as a JPEG or PNG data URL."
    )
    parts: list[Part] = Field(default_factory=list, max_length=99)

    @model_validator(mode="after")
    def validate_runs(self):
        for part in self.parts:
            runs = part.selection
            if len(runs) % 2:
                raise ValueError("Unpaired selection run")
            end = 0
            for start, length in zip(runs[::2], runs[1::2]):
                if (
                    start < end
                    or length <= 0
                    or start + length > self.width * self.height
                ):
                    raise ValueError("Invalid selection run")
                end = start + length
        return self


class PublishedDiagram(RasterDiagram):
    version: Literal[1] = 1


class CatalogEntry(DiagramMetadata):
    file: str = Field(
        description="Immutable, content-addressed diagram package filename."
    )


class CatalogIndex(BaseModel):
    version: Literal[1] = 1
    diagrams: list[CatalogEntry]


class DraftSummary(DiagramMetadata):
    regionCount: int


class Diagram(DiagramMetadata, RasterDiagram):
    def package(self):
        return {
            "version": 1,
            **self.model_dump(include={"width", "height", "image", "parts"}),
        }

    def entry(self, filename):
        return {
            **self.model_dump(
                include={"id", "title", "subject", "chapter", "grades", "aliases"}
            ),
            "file": filename,
        }

    def hidden_regions(self):
        """Match the student decoder's overlap priority before publishing."""
        pixels = bytearray(self.width * self.height)
        order = sorted(
            range(len(self.parts)),
            key=lambda index: (-sum(self.parts[index].selection[1::2]), index),
        )
        for index in order:
            runs = self.parts[index].selection
            for start, length in zip(runs[::2], runs[1::2]):
                pixels[start : start + length] = bytes([index + 1]) * length
        visible = set(pixels)
        return [
            part.label
            for index, part in enumerate(self.parts)
            if index + 1 not in visible
        ]
