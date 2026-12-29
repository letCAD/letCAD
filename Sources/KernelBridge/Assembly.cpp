// A STEP of several parts, each with a name and a colour, and what a viewer needs to draw a solid's edges.
#include "Bridge.hpp"

#include <BOPAlgo_Options.hxx>
#include <BRepAdaptor_Curve.hxx>
#include <BRepBuilderAPI_Copy.hxx>
#include <BRepLib.hxx>
#include <BRep_Tool.hxx>
#include <GCPnts_TangentialDeflection.hxx>
#include <IFSelect_ReturnStatus.hxx>
#include <Message.hxx>
#include <Message_Messenger.hxx>
#include <Message_Printer.hxx>
#include <Poly_Polygon3D.hxx>
#include <Poly_PolygonOnTriangulation.hxx>
#include <Poly_Triangulation.hxx>
#include <Precision.hxx>
#include <Quantity_Color.hxx>
#include <STEPCAFControl_Reader.hxx>
#include <STEPCAFControl_Writer.hxx>
#include <TCollection_AsciiString.hxx>
#include <TCollection_ExtendedString.hxx>
#include <TDF_Label.hxx>
#include <TDF_LabelSequence.hxx>
#include <TDataStd_Name.hxx>
#include <TDocStd_Document.hxx>
#include <TopLoc_Location.hxx>
#include <XCAFDoc_ColorTool.hxx>
#include <XCAFDoc_DocumentTool.hxx>
#include <XCAFDoc_ShapeTool.hxx>
#include <gp_Trsf.hxx>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <memory>
#include <vector>

// MARK: - A document

struct KBDocument {
    occ::handle<TDocStd_Document> file = new TDocStd_Document("BinXCAF");
    std::vector<TDF_Label> labels;  // a label's number is its place in here

    KBDocument() { XCAFDoc_DocumentTool::Set(file->Main()); }

    occ::handle<XCAFDoc_ShapeTool> shapes() const { return XCAFDoc_DocumentTool::ShapeTool(file->Main()); }
    occ::handle<XCAFDoc_ColorTool> colors() const { return XCAFDoc_DocumentTool::ColorTool(file->Main()); }

    int64_t number(const TDF_Label &label) {
        if (label.IsNull()) return -1;
        const auto known = std::find(labels.begin(), labels.end(), label);
        if (known != labels.end()) return known - labels.begin();
        labels.push_back(label);
        return int64_t(labels.size()) - 1;
    }
    TDF_Label label(int64_t number) const {
        return number >= 0 && number < int64_t(labels.size()) ? labels[size_t(number)] : TDF_Label();
    }
};

KBDocument *kbDocument(void) {
    return answer(static_cast<KBDocument *>(nullptr), [] { return new KBDocument(); });
}

void kbReleaseDocument(KBDocument *document) { delete document; }

int64_t kbDocumentAdd(KBDocument *document, KBIn shape, bool assembly) {
    return answer(int64_t(-1), [&] { return document->number(document->shapes()->AddShape(shape->shape, assembly)); });
}

int64_t kbDocumentNew(KBDocument *document) {
    return answer(int64_t(-1), [&] { return document->number(document->shapes()->NewShape()); });
}

int64_t kbDocumentPlace(KBDocument *document, int64_t assembly, int64_t shape, KBVector move) {
    return answer(int64_t(-1), [&] {
        const TDF_Label into = document->label(assembly), what = document->label(shape);
        if (into.IsNull() || what.IsNull() || !isFinite(move)) return int64_t(-1);
        gp_Trsf to;
        to.SetTranslation(vector(move));
        return document->number(document->shapes()->AddComponent(into, what, TopLoc_Location(to)));
    });
}

bool kbDocumentHas(const KBDocument *document, int64_t label) { return !document->label(label).IsNull(); }

bool kbDocumentName(KBDocument *document, int64_t label, const char *name) {
    return answer(false, [&] {
        const TDF_Label at = document->label(label);
        if (at.IsNull()) return false;
        TDataStd_Name::Set(at, TCollection_ExtendedString(name, true));  // true: it is UTF-8
        return true;
    });
}

void kbDocumentColor(KBDocument *document, int64_t label, double red, double green, double blue) {
    answer(false, [&] {
        const TDF_Label at = document->label(label);
        if (at.IsNull()) return false;
        document->colors()->SetColor(at, Quantity_Color(red, green, blue, Quantity_TOC_RGB), XCAFDoc_ColorSurf);
        return true;
    });
}

void kbDocumentUpdate(KBDocument *document) {
    answer(false, [&] {
        document->shapes()->UpdateAssemblies();
        return true;
    });
}

bool kbDocumentWrite(const KBDocument *document, const char *path) {
    return answer(false, [&] {
        const std::lock_guard<std::mutex> alone(filesLock());
        STEPCAFControl_Writer writer;
        writer.SetNameMode(true);
        writer.SetColorMode(true);
        return writer.Transfer(document->file, STEPControl_AsIs) && writer.Write(path) == IFSelect_RetDone;
    });
}

// MARK: - Reading one

KBDocument *kbDocumentRead(const char *path) {
    return answer(static_cast<KBDocument *>(nullptr), [&]() -> KBDocument * {
        const std::lock_guard<std::mutex> alone(filesLock());
        auto document = std::make_unique<KBDocument>();
        STEPCAFControl_Reader reader;
        reader.SetNameMode(true);
        reader.SetColorMode(true);
        if (reader.ReadFile(path) != IFSelect_RetDone || !reader.Transfer(document->file)) return nullptr;
        return document.release();
    });
}

double kbDocumentUnit(const KBDocument *document) {
    return answer(0.0, [&] {
        double metres = 0;
        return XCAFDoc_DocumentTool::GetLengthUnit(document->file, metres) ? metres : 0;
    });
}

int64_t kbDocumentItem(KBDocument *document, int64_t in, int32_t index) {
    return answer(int64_t(-1), [&] {
        TDF_LabelSequence found;
        if (in < 0) document->shapes()->GetFreeShapes(found);
        else if (const TDF_Label at = document->label(in); !at.IsNull()) XCAFDoc_ShapeTool::GetComponents(at, found);
        return index >= 0 && index < found.Length() ? document->number(found.Value(index + 1)) : int64_t(-1);
    });
}

bool kbDocumentIsAssembly(const KBDocument *document, int64_t label) {
    return answer(false, [&] {
        const TDF_Label at = document->label(label);
        return !at.IsNull() && XCAFDoc_ShapeTool::IsAssembly(at);
    });
}

int64_t kbDocumentUsed(KBDocument *document, int64_t label) {
    return answer(int64_t(-1), [&] {
        const TDF_Label at = document->label(label);
        TDF_Label used;
        return !at.IsNull() && XCAFDoc_ShapeTool::GetReferredShape(at, used) ? document->number(used) : int64_t(-1);
    });
}

char *kbDocumentNameOf(const KBDocument *document, int64_t label) {
    return answer(static_cast<char *>(nullptr), [&]() -> char * {
        const TDF_Label at = document->label(label);
        occ::handle<TDataStd_Name> name;
        if (at.IsNull() || !at.FindAttribute(TDataStd_Name::GetID(), name)) return nullptr;
        const TCollection_AsciiString text(name->Get());  // as UTF-8
        char *copy = allocate<char>(size_t(text.Length()) + 1);
        std::memcpy(copy, text.ToCString(), size_t(text.Length()));
        return copy;
    });
}

bool kbDocumentColorOf(const KBDocument *document, int64_t label, KBVector *color) {
    return answer(false, [&] {
        const TDF_Label at = document->label(label);
        Quantity_Color found;
        if (at.IsNull()) return false;
        for (const XCAFDoc_ColorType kind : {XCAFDoc_ColorSurf, XCAFDoc_ColorGen, XCAFDoc_ColorCurv}) {
            if (!document->colors()->GetColor(at, kind, found)) continue;
            *color = {found.Red(), found.Green(), found.Blue()};
            return true;
        }
        return false;
    });
}

KBMade kbDocumentShape(const KBDocument *document, int64_t label) {
    return made([&] {
        const TDF_Label at = document->label(label);
        return at.IsNull() ? TopoDS_Shape() : XCAFDoc_ShapeTool::GetShape(at);
    });
}

// MARK: - Edges, for drawing

KBMade kbSmoothEdgesMarked(KBIn shape, double degrees) {
    return made([&] {
        // the marks are kept in the edges, so they go on a copy
        const TopoDS_Shape copy = BRepBuilderAPI_Copy(shape->shape, false, true).Shape();
        BRepLib::EncodeRegularity(copy, degrees * M_PI / 180);
        return copy;
    });
}

int32_t kbEdgeSmoothness(KBIn edge) {
    return answer(0, [&] {
        return edge->shape.ShapeType() == TopAbs_EDGE ? int32_t(BRep_Tool::MaxContinuity(TopoDS::Edge(edge->shape))) : 0;
    });
}

KBNumbers kbEdgeMeshPoints(KBIn edge) {
    return answer(KBNumbers{nullptr, 0}, [&] {
        const TopoDS_Edge &on = TopoDS::Edge(edge->shape);
        std::vector<gp_Pnt> found;
        TopLoc_Location place;
        occ::handle<Poly_Triangulation> mesh;
        occ::handle<Poly_PolygonOnTriangulation> corners;
        BRep_Tool::PolygonOnTriangulation(on, corners, mesh, place);
        if (!corners.IsNull() && !mesh.IsNull()) {
            for (int i = 1; i <= corners->NbNodes(); i++) found.push_back(mesh->Node(corners->Node(i)));
        } else if (const auto polygon = BRep_Tool::Polygon3D(on, place); !polygon.IsNull()) {
            for (const gp_Pnt &p : polygon->Nodes()) found.push_back(p);
        }
        auto *points = allocate<KBVector>(found.size());
        for (size_t i = 0; i < found.size(); i++) points[i] = out(found[i].Transformed(place.Transformation()).XYZ());
        return KBNumbers{&points->x, int32_t(found.size())};
    });
}

KBNumbers kbEdgeDrawnPoints(KBIn edge, double angle, double deflection, int32_t atLeast) {
    return answer(KBNumbers{nullptr, 0}, [&] {
        // smaller ones make it go on for a million points
        if (!(angle >= Precision::Angular()) || !(deflection >= Precision::Confusion())) return KBNumbers{nullptr, 0};
        const TopoDS_Edge &on = TopoDS::Edge(edge->shape);
        const GCPnts_TangentialDeflection drawn(BRepAdaptor_Curve(on), angle, deflection, std::max(atLeast, 2));
        const int32_t count = drawn.NbPoints();
        auto *values = allocate<double>(size_t(count) * 4);
        for (int32_t i = 0; i < count; i++) {
            const gp_Pnt at = drawn.Value(i + 1);
            double *value = values + i * 4;
            value[0] = drawn.Parameter(i + 1);
            at.Coord(value[1], value[2], value[3]);
        }
        return KBNumbers{values, count};
    });
}

// MARK: - Settings for the whole program

bool kbTraceLevel(int32_t level) {
    return answer(false, [&] {
        bool any = false;
        for (const occ::handle<Message_Printer> &printer : Message::DefaultMessenger()->Printers()) {
            printer->SetTraceLevel(Message_Gravity(std::clamp(level, 0, 4)));
            any = true;
        }
        return any;
    });
}

void kbUseAllCores(bool on) { BOPAlgo_Options::SetParallelMode(on); }
